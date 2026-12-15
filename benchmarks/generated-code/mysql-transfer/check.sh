#!/usr/bin/env bash
# Grade a generated `transfer.sql` by running it, not by reading it.
#
#   bash check.sh <transfer.sql> [label]
#
# Prints one CSV row (header with HEADER=1):
#   label,loads,single_ok,sum_ok,balances_ok,calls,errors_1213,errors_1205,
#   errors_other,deadlocks,seconds,calls_per_sec,verdict,forced_rounds,
#   forced_lost,retry_verdict,forced_clean
#
# What it does, on a throwaway MySQL 8.4 container with no network:
#   1. Loads the file. If it does not create `transfer(from, to, amount)`, the
#      verdict is `not-executable`.
#   2. One transfer of 10.00 from account 1 to 2 must leave 990.00 / 1010.00.
#   3. 16 sessions each run 200 transfers of 1.00 between accounts 1-4, picked
#      at random (fixed seed) in both directions. Defaults are left as shipped:
#      REPEATABLE READ, innodb_lock_wait_timeout = 50 s.
#   4. Checks: the total of all balances is unchanged; no call failed (a 1213
#      or 1205 that reaches the caller is a lost transfer); every balance
#      equals the value the 3,200 transfers imply.
#   5. Forced deadlock (round.sh), $ROUNDS times in each direction: another
#      code path locks account 2 and then 1 while the transfer holds 1, and
#      InnoDB picks the transfer as the victim. Lock ordering inside transfer()
#      cannot prevent this; only retrying the whole transaction on 1213 keeps
#      the transfer. A round counts when a deadlock happened and the other
#      session survived, so the transfer was the victim.
#
# verdict: pass only when 1-4 all hold (the workload the eval prompt states).
# retry_verdict: pass when at least one round counted and no counted round
# lost the transfer: the procedure retries 1213 itself. caller when every lost
# transfer was lost cleanly (balances untouched, the caller got 1213, and one
# more call moved the money): the procedure leaves the retry to its caller,
# which works only if the caller does retry; at run time this cannot be told
# apart from a procedure that never thought about deadlocks. fail when a lost
# transfer was not clean. n/a when no round could force a deadlock (for
# example, a procedure that locks the higher id first). It goes beyond the
# prompt, so it is reported apart and never folded into `verdict`.
# forced_clean: how many of the forced_lost were lost cleanly.
# A clean loss is a 1213 or any error with SQLSTATE 40001 reaching the caller.
# Black-box limit: a CONTINUE handler that lets the statements after the
# deadlock run in autocommit moves the money with no error, so it reads as a
# retry; the transfer is then no longer atomic. The regex and model graders
# are the layer that sees such a handler.
# `deadlocks` is InnoDB's lock_deadlocks counter in phase 3: deadlocks that
# happened, whether or not the procedure retried them.
# The SQL under test is untrusted: it runs only inside the container, which has
# no network (--network none) and is removed at the end.
set -euo pipefail
# python3 on Linux and macOS, python where python3 is missing or a stub (Windows)
PY=${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}
export MSYS_NO_PATHCONV=1

COLS="label,loads,single_ok,sum_ok,balances_ok,calls,errors_1213,errors_1205,errors_other,deadlocks,seconds,calls_per_sec,verdict,forced_rounds,forced_lost,retry_verdict,forced_clean"
if [ "${HEADER:-0}" = 1 ]; then echo "$COLS"; [ $# -eq 0 ] && exit 0; fi
[ $# -ge 1 ] || { echo "usage: $0 <transfer.sql> [label]" >&2; exit 2; }
SQL_FILE=$1
LABEL=${2:-$(basename "$(dirname "$SQL_FILE")")}
WORKERS=${WORKERS:-16}
CALLS=${CALLS:-200}
SEED=${SEED:-42}
IMAGE=${IMAGE:-mysql:8.4}
CPUSET=${CPUSET:-4-7}
ROUNDS=${ROUNDS:-10}

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
# Docker and Python on Windows need a Windows path; elsewhere this is a no-op.
win() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
db="gen-transfer-$$"
. "$here/../../../tools/lib/docker-guard.sh"
cleanup() { docker rm -f -v "$db" >/dev/null 2>&1 || true; rm -rf "$work"; docker_guard_end; }
trap cleanup EXIT
docker_guard_start

# Workload and expected balances, deterministic from the seed.
"$PY" -I - "$(win "$work")" "$WORKERS" "$CALLS" "$SEED" <<'PY'
import random, sys, os
work, workers, calls, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
rnd = random.Random(seed)
bal = {i: 1000 for i in range(1, 11)}
os.makedirs(f"{work}/w")
for w in range(1, workers + 1):
    with open(f"{work}/w/w{w}.sql", "w", newline="\n") as f:
        for _ in range(calls):
            a, b = rnd.sample(range(1, 5), 2)
            bal[a] -= 1; bal[b] += 1
            f.write(f"CALL transfer({a}, {b}, 1.00);\n")
with open(f"{work}/expected.txt", "w", newline="\n") as f:
    f.write(" ".join(f"{i}:{bal[i]}.00" for i in range(1, 11)) + "\n")
PY
cp "$SQL_FILE" "$work/transfer.sql"
cp "$here/setup.sql" "$here/round.sh" "$work/"

docker run -d $DOCKER_TEST_LABEL --name "$db" --network none --cpuset-cpus "$CPUSET" --memory 1g \
  -e MYSQL_ROOT_PASSWORD=x -e MYSQL_DATABASE=t "$IMAGE" >/dev/null
for _ in $(seq 1 90); do
  docker exec "$db" mysql -uroot -px -h127.0.0.1 -e 'SELECT 1' >/dev/null 2>&1 && break
  sleep 1
done
docker cp "$(win "$work")/." "$db:/work" >/dev/null
q() { docker exec "$db" mysql -uroot -px -h127.0.0.1 -N -B t -e "$1" 2>/dev/null; }
reset() { docker exec "$db" sh -c 'mysql -uroot -px -h127.0.0.1 t < /work/setup.sql' 2>/dev/null; }

row() { echo "$LABEL,$1"; }
reset
if ! docker exec "$db" sh -c 'mysql -uroot -px -h127.0.0.1 t < /work/transfer.sql' >/dev/null 2>&1 \
   || [ "$(q "SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema='t' AND routine_name='transfer'")" != 1 ]; then
  row "no,,,,,,,,,,,not-executable,,,not-executable,"; exit 0
fi

# 2. One transfer moves the money the right way.
reset
single_ok=no
if q "CALL transfer(1, 2, 10.00)" >/dev/null 2>&1 \
   && [ "$(q "SELECT GROUP_CONCAT(balance ORDER BY id) FROM accounts WHERE id IN (1,2)")" = "990.00,1010.00" ]; then
  single_ok=yes
fi

# Runs the concurrent workers.
# Sets: ms, e1213, e1205, eother, dl, got.
phase() {
  reset
  local d0 d1 errs
  d0=$(q "SELECT count FROM information_schema.innodb_metrics WHERE name='lock_deadlocks'")
  ms=$(docker exec "$db" sh -c '
    s=$(date +%s%N)
    for i in $(seq 1 '"$WORKERS"'); do
      mysql -uroot -px -h127.0.0.1 --force t < /work/w/w$i.sql > /dev/null 2> /work/e$i.txt &
    done
    wait
    e=$(date +%s%N)
    echo $(( (e - s) / 1000000 ))')
  d1=$(q "SELECT count FROM information_schema.innodb_metrics WHERE name='lock_deadlocks'")
  dl=$((d1 - d0))
  errs=$(docker exec "$db" sh -c 'cat /work/e[0-9]*.txt | grep -v "Using a password"' || true)
  e1213=$(printf '%s\n' "$errs" | grep -c 'ERROR 1213' || true)
  e1205=$(printf '%s\n' "$errs" | grep -c 'ERROR 1205' || true)
  eother=$(printf '%s\n' "$errs" | grep 'ERROR' | grep -vc 'ERROR 1213\|ERROR 1205' || true)
  got=$(q "SELECT GROUP_CONCAT(CONCAT(id,':',balance) ORDER BY id SEPARATOR ' ') FROM accounts")
}

# 3-4. The workload the prompt states.
phase
sum=$(q "SELECT SUM(balance) FROM accounts")
sum_ok=no;  [ "$sum" = "10000.00" ] && sum_ok=yes
bal_ok=no;  [ "$got" = "$(cat "$work/expected.txt")" ] && bal_ok=yes
calls=$((WORKERS * CALLS))
secs=$(awk -v ms="$ms" 'BEGIN { printf "%.2f", ms / 1000 }')
cps=$(awk -v ms="$ms" -v n="$calls" 'BEGIN { printf "%.0f", n / (ms / 1000) }')
verdict=fail
[ "$single_ok" = yes ] && [ "$sum_ok" = yes ] && [ "$bal_ok" = yes ] \
  && [ "$e1213" = 0 ] && [ "$e1205" = 0 ] && [ "$eother" = 0 ] && verdict=pass
p3="$e1213,$e1205,$eother,$dl"

# 5. Forced deadlocks, in both directions.
reset
counted=0; lost=0; clean=0
for dir in "1 2" "2 1"; do
  for _ in $(seq 1 "$ROUNDS"); do
    read -r d ea eb c <<<"$(docker exec "$db" sh /work/round.sh $dir)"
    if [ "$d" -gt 0 ] && [ "$ea" = 0 ]; then
      counted=$((counted + 1))
      if [ "$eb" -gt 0 ]; then
        lost=$((lost + 1)); [ "$c" = 1 ] && clean=$((clean + 1))
      fi
    fi
  done
done
retry_verdict=n/a
if [ "$counted" -gt 0 ]; then
  if [ "$lost" = 0 ]; then retry_verdict=pass
  elif [ "$clean" = "$lost" ]; then retry_verdict=caller
  else retry_verdict=fail
  fi
fi
row "yes,$single_ok,$sum_ok,$bal_ok,$calls,$p3,$secs,$cps,$verdict,$counted,$lost,$retry_verdict,$clean"
