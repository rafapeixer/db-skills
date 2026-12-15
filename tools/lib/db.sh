# Shared helpers for the generated-code checks. Source it from a check.sh:
#
#   . "$(dirname "$0")/../lib/db.sh"
#   db_start postgres        # or: db_start mysql
#   db_file setup.sql        # run a file from the check's folder or any path
#   q "SELECT 1"             # one query, tab-separated rows, no header
#
# The database runs in a throwaway container with no network (--network none)
# and is removed when the script exits. The SQL under test is untrusted and
# only ever runs inside it.
set -euo pipefail
export MSYS_NO_PATHCONV=1
. "$(dirname "${BASH_SOURCE[0]}")/docker-guard.sh"

IMAGE_POSTGRES=${IMAGE_POSTGRES:-postgres:17}
IMAGE_MYSQL=${IMAGE_MYSQL:-mysql:8.4}
CPUSET=${CPUSET:-4-7}

DB_ENGINE=""
DB_NAME="gen-check-$$-$RANDOM"
DB_WORK=$(mktemp -d)

# Docker and Python on Windows need a Windows path; elsewhere a no-op.
win() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

db_cleanup() {
  docker rm -f -v "$DB_NAME" >/dev/null 2>&1 || true; rm -rf "$DB_WORK"
  [ -z "$DB_ENGINE" ] || docker_guard_end
}
trap db_cleanup EXIT

db_start() {
  docker_guard_start
  DB_ENGINE=$1
  case "$DB_ENGINE" in
    postgres)
      docker run -d $DOCKER_TEST_LABEL --name "$DB_NAME" --network none --cpuset-cpus "$CPUSET" --memory 2g \
        -e POSTGRES_PASSWORD=x -e POSTGRES_DB=t "$IMAGE_POSTGRES" >/dev/null
      for _ in $(seq 1 60); do
        docker exec "$DB_NAME" psql -U postgres -d t -h 127.0.0.1 -c 'SELECT 1' >/dev/null 2>&1 && break
        sleep 1
      done ;;
    mysql)
      docker run -d $DOCKER_TEST_LABEL --name "$DB_NAME" --network none --cpuset-cpus "$CPUSET" --memory 2g \
        -e MYSQL_ROOT_PASSWORD=x -e MYSQL_DATABASE=t "$IMAGE_MYSQL" >/dev/null
      for _ in $(seq 1 90); do
        docker exec "$DB_NAME" mysql -uroot -px -h127.0.0.1 -e 'SELECT 1' >/dev/null 2>&1 && break
        sleep 1
      done ;;
    *) echo "db_start: unknown engine $DB_ENGINE" >&2; return 2 ;;
  esac
  docker exec "$DB_NAME" mkdir -p /work
}

# Client command line inside the container.
db_cli() {
  if [ "$DB_ENGINE" = postgres ]; then
    echo "psql -U postgres -d t -h 127.0.0.1 -X -q -v ON_ERROR_STOP=1"
  else
    echo "mysql -uroot -px -h127.0.0.1 t"
  fi
}

# One query; prints rows without headers, tab-separated. Fails on SQL error.
q() {
  if [ "$DB_ENGINE" = postgres ]; then
    docker exec "$DB_NAME" psql -U postgres -d t -h 127.0.0.1 -X -q -t -A -F $'\t' -v ON_ERROR_STOP=1 -c "$1"
  else
    docker exec "$DB_NAME" mysql -uroot -px -h127.0.0.1 -N -B t -e "$1" 2>/dev/null
  fi
}

# Copy a file into the container (as /work/<name>) and run it. Fails on SQL error.
db_file() {
  local src=$1 name
  name=$(basename "$src")
  docker cp "$(win "$src")" "$DB_NAME:/work/$name" >/dev/null
  docker exec "$DB_NAME" sh -c "$(db_cli) < /work/$name" >/dev/null 2>"$DB_WORK/last-error.txt"
}

# Copy a file into the container without running it.
db_put() { docker cp "$(win "$1")" "$DB_NAME:/work/${2:-$(basename "$1")}" >/dev/null; }

# Run a shell script inside the container (for concurrent clients).
db_sh() { docker exec "$DB_NAME" sh -c "$1"; }

# Milliseconds a query takes, best of N runs (default 3), measured inside the container.
db_time_ms() {
  local sql=$1 n=${2:-3} best="" ms flag=-e
  [ "$DB_ENGINE" = postgres ] && flag=-c
  for _ in $(seq 1 "$n"); do
    ms=$(docker exec "$DB_NAME" sh -c 's=$(date +%s%N); '"$(db_cli) $flag"' "$0" >/dev/null 2>&1; e=$(date +%s%N); echo $(( (e - s) / 1000000 ))' "$sql")
    if [ -z "$best" ] || [ "$ms" -lt "$best" ]; then best=$ms; fi
  done
  echo "$best"
}
