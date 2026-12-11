# Keeps throwaway test databases from filling the disk. Source it from any
# script that starts containers, then:
#
#   docker_guard_start          # before the first `docker run`
#   docker run $DOCKER_TEST_LABEL ...   # unquoted: it is two words
#   docker rm -f -v <name>      # -v removes the data volume with the container
#
# docker_guard_start refuses to run when the disk that holds Docker's data has
# less than MIN_FREE_GB free (default 20), and removes test containers left by
# an earlier run that was killed before its cleanup. On exit it warns when the
# run left anonymous volumes behind.
#
# A database image declares a data volume; `docker rm -f` without -v leaves it
# behind, about 2 GB per migration replay. On Docker Desktop that space stays
# inside its virtual disk on the system drive.

DOCKER_TEST_LABEL_KV="lurie.test=1"
DOCKER_TEST_LABEL="--label $DOCKER_TEST_LABEL_KV"
MIN_FREE_GB=${MIN_FREE_GB:-20}
# Test containers still running after this many hours are treated as stuck.
STALE_HOURS=${STALE_HOURS:-6}

# Free GB on the disk that holds Docker's data. Docker Desktop on Windows keeps
# it in a virtual disk under %LOCALAPPDATA%\Docker unless moved; set
# DOCKER_DATA_DIR when you moved it. On Linux it is the Docker root dir.
docker_free_gb() {
  local dir=${DOCKER_DATA_DIR:-}
  if [ -z "$dir" ]; then
    if command -v cygpath >/dev/null 2>&1; then
      dir=$(cygpath -u "${LOCALAPPDATA:-C:/}")
    elif [ "$(uname -s)" = Darwin ]; then
      dir=$HOME
    else
      dir=$(docker info --format '{{.DockerRootDir}}' 2>/dev/null || true)
      [ -n "$dir" ] && [ -d "$dir" ] || dir=/
    fi
  fi
  df -Pk "$dir" | awk 'NR == 2 { print int($4 / 1048576) }'
}

docker_anon_volumes() {
  docker volume ls -q -f dangling=true 2>/dev/null | grep -cE '^[0-9a-f]{64}$' || true
}

# Remove test containers (and their volumes) that an earlier run left: any
# that stopped, and any still running after STALE_HOURS.
docker_reap() {
  local id created now age
  for id in $(docker ps -aq --filter "label=$DOCKER_TEST_LABEL_KV" \
                --filter status=exited --filter status=created --filter status=dead); do
    docker rm -f -v "$id" >/dev/null 2>&1 || true
  done
  now=$(date +%s)
  for id in $(docker ps -q --filter "label=$DOCKER_TEST_LABEL_KV"); do
    created=$(docker inspect -f '{{.Created}}' "$id" 2>/dev/null) || continue
    age=$(( (now - $(date -d "$created" +%s 2>/dev/null || echo "$now")) / 3600 ))
    [ "$age" -ge "$STALE_HOURS" ] && docker rm -f -v "$id" >/dev/null 2>&1 || true
  done
}

docker_guard_end() {
  local after
  after=$(docker_anon_volumes)
  if [ "${after:-0}" -gt "${DOCKER_GUARD_VOLUMES:-0}" ]; then
    echo "warning: this run left $((after - DOCKER_GUARD_VOLUMES)) anonymous Docker volume(s); list them with: docker volume ls -f dangling=true" >&2
  fi
}

docker_guard_start() {
  local free
  docker info >/dev/null 2>&1 || { echo "Docker is not running" >&2; exit 1; }
  docker_reap
  free=$(docker_free_gb)
  if [ "${free:-0}" -lt "$MIN_FREE_GB" ]; then
    echo "only ${free} GB free on the disk that holds Docker's data; need ${MIN_FREE_GB} (MIN_FREE_GB). Free space first: docker system df" >&2
    exit 1
  fi
  DOCKER_GUARD_VOLUMES=$(docker_anon_volumes)
}
