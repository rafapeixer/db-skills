#!/usr/bin/env bash
# Migration replay: run a PostgreSQL migration against a throwaway copy of your
# schema, filled with synthetic rows and under live read/write traffic, and
# measure what production would feel.
#
#   bash tools/migration-replay/replay.sh <schema.sql> <migration.sql>
#
# Options (environment):
#   ROWS=1000000        synthetic rows per table
#   RUNNER=plain        how your tool runs the file: plain (each statement on
#                       its own, like psql -f), single-txn (the whole file in
#                       one transaction: Rails, Alembic, Flyway by default) or
#                       goose (the Up section, in a transaction unless it has
#                       `-- +goose NO TRANSACTION`)
#   PROD_ROWS=          rows of the biggest traffic table in production, to
#                       project blocking that grows with the table
#   WINDOW=30           seconds of traffic per phase
#   BLOCKER_SECS=15     how long the long-running reader holds its lock (phase 2)
#   PG_VERSION=17
#   FORMAT=text         text (a report) or csv (one row; HEADER=1 adds the header)
#
# Phase 1, the migration's own work: traffic runs (reads and writes by primary
# key on every table), the migration starts 3 s in, and the worst latency of
# reads and writes while it runs is recorded, with the strongest lock it held.
# Phase 2, the lock queue: a report-style transaction holds ACCESS SHARE on
# every table for BLOCKER_SECS, then the migration starts. A migration that
# needs ACCESS EXCLUSIVE waits behind it, and every query queues behind the
# migration, unless it set lock_timeout and gave up.
#
# Nothing here connects to your database: everything runs in a local container
# with no network, removed at the end. Requires Docker and Python 3.
set -euo pipefail
# python3 on Linux and macOS, python where python3 is missing or a stub (Windows)
PY=${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}
here=$(cd "$(dirname "$0")" && pwd)
PG_VERSION=${PG_VERSION:-17}
IMAGE_POSTGRES=${IMAGE_POSTGRES:-postgres:$PG_VERSION}
. "$here/../lib/db.sh"

COLS="runner,rows,phase1_status,phase1_ms,phase1_max_read_ms,phase1_max_write_ms,phase1_lock_wait_ms,strongest_lock,small_ms,full_ms,grows_with_table,phase2_status,phase2_max_read_ms,phase2_max_write_ms,projected_block_s,verdict"
if [ "${HEADER:-0}" = 1 ]; then echo "$COLS"; [ $# -eq 0 ] && exit 0; fi
[ $# -eq 2 ] || { echo "usage: $0 <schema.sql> <migration.sql>" >&2; exit 2; }
SCHEMA=$1; MIGRATION=$2
ROWS=${ROWS:-1000000}
RUNNER=${RUNNER:-plain}
WINDOW=${WINDOW:-30}
BLOCKER_SECS=${BLOCKER_SECS:-15}
PROD_ROWS=${PROD_ROWS:-}
FORMAT=${FORMAT:-text}
log() { [ "$FORMAT" = text ] && echo "$*" >&2 || true; }

# The file the runner would execute.
"$PY" -I - "$(win "$MIGRATION")" "$RUNNER" "$(win "$DB_WORK")/migration.run.sql" "$(win "$DB_WORK")/mode" <<'PY'
import sys, re
src, runner, out, mode_file = sys.argv[1:]
text = open(src, encoding="utf-8").read()
mode = {"plain": "plain", "single-txn": "single-txn"}.get(runner)
if runner == "goose":
    up = re.split(r"^--\s*\+goose\s+Down\b.*$", text, flags=re.M | re.I)[0]
    m = re.search(r"^--\s*\+goose\s+Up\b.*$", up, flags=re.M | re.I)
    up = up[m.end():] if m else up
    mode = "plain" if re.search(r"^--\s*\+goose\s+NO\s+TRANSACTION", text, flags=re.M | re.I) else "single-txn"
    text = up
if mode is None:
    sys.exit(f"unknown RUNNER {runner}")
open(out, "w", encoding="utf-8", newline="\n").write(text)
open(mode_file, "w").write(mode)
PY
MODE=$(cat "$DB_WORK/mode")

log "Starting PostgreSQL $PG_VERSION (no network)..."
db_start postgres
q "ALTER SYSTEM SET max_wal_size = '4GB'" >/dev/null
# Every lock wait over 10 ms is logged with its exact duration ("acquired ...
# after N ms"). That measures blocking caused by locks only; a slow CPU or a
# noisy neighbour cannot produce those lines.
q "ALTER SYSTEM SET log_lock_waits = on" >/dev/null
q "ALTER SYSTEM SET deadlock_timeout = '10ms'" >/dev/null
q "ALTER SYSTEM SET log_line_prefix = '%m [%p] app=%a '" >/dev/null
q "SELECT pg_reload_conf()" >/dev/null

log "Loading schema..."
if ! db_file "$SCHEMA"; then
  echo "schema failed to load:" >&2; cat "$DB_WORK/last-error.txt" >&2; exit 1
fi

log "Filling every table with $ROWS rows..."
db_put "$here/fill.sql"
db_sh "psql -U postgres -d t -h 127.0.0.1 -X -q -v ON_ERROR_STOP=1 -v rows=$ROWS -f /work/fill.sql" >/dev/null
q "VACUUM ANALYZE" >/dev/null

# Traffic: tables with a single-column integer primary key.
mapfile -t TABLES < <(q "
  SELECT c.relname || ' ' || a.attname || ' ' || coalesce((
           SELECT b.attname FROM pg_attribute b
           WHERE b.attrelid = c.oid AND b.attnum > 0 AND NOT b.attisdropped
             AND b.attnum <> a.attnum AND b.attgenerated = '' AND b.attidentity = ''
           ORDER BY b.attnum LIMIT 1), a.attname)
  FROM pg_index i
  JOIN pg_class c ON c.oid = i.indrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'public'
  JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = i.indkey[0]
  WHERE i.indisprimary AND i.indnatts = 1
    AND a.atttypid IN ('int2'::regtype, 'int4'::regtype, 'int8'::regtype)
  ORDER BY c.relname")
[ ${#TABLES[@]} -gt 0 ] || { echo "no table with a single integer primary key to send traffic to" >&2; exit 1; }
: > "$DB_WORK/read.sql"; : > "$DB_WORK/write.sql"; tlist=""
for t in "${TABLES[@]}"; do
  read -r rel pk col <<<"$t"
  printf '\\set id random(1, %s)\nSELECT * FROM %s WHERE %s = :id;\n' "$ROWS" "$rel" "$pk" >> "$DB_WORK/read.sql"
  printf '\\set id random(1, %s)\nUPDATE %s SET %s = %s WHERE %s = :id;\n' "$ROWS" "$rel" "$col" "$col" "$pk" >> "$DB_WORK/write.sql"
  tlist="$tlist${tlist:+,}'$rel'"
done
db_put "$DB_WORK/read.sql"; db_put "$DB_WORK/write.sql"; db_put "$DB_WORK/migration.run.sql"
# Phase 2's open transaction also holds one uncommitted write (ROW EXCLUSIVE),
# like any busy table has, so a migration whose lock conflicts with writes
# waits in plain sight and its requested lock mode is always recorded.
BLOCKER_WRITE=""
for t in "${TABLES[@]}"; do
  read -r rel pk col <<<"$t"
  BLOCKER_WRITE="$BLOCKER_WRITE UPDATE $rel SET $col = $col WHERE $pk = 1;"
done
docker exec "$DB_NAME" psql -U postgres -d postgres -h 127.0.0.1 -X -q -c "CREATE DATABASE base TEMPLATE t" >/dev/null

# Does the migration's run time grow with the table? Time it, with no traffic,
# on a copy with a tenth of the rows. A statement that only changes the
# catalog takes the same time at any size; one that scans or rewrites does not.
log "Timing the migration on a tenth of the rows..."
SMALL_ROWS=$(( ROWS / 10 ))
docker exec "$DB_NAME" psql -U postgres -d postgres -h 127.0.0.1 -X -q -c "CREATE DATABASE small" >/dev/null
db_sh "psql -U postgres -d small -h 127.0.0.1 -X -q -v ON_ERROR_STOP=1 -f /work/$(basename "$SCHEMA") && psql -U postgres -d small -h 127.0.0.1 -X -q -v ON_ERROR_STOP=1 -v rows=$SMALL_ROWS -f /work/fill.sql && psql -U postgres -d small -h 127.0.0.1 -X -q -c 'VACUUM ANALYZE'" >/dev/null 2>&1
time_on() {  # db -> ms of one migration run, no traffic
  local mflags=""; [ "$MODE" = single-txn ] && mflags="-1"
  db_sh 's=$(date +%s%N); psql -U postgres -h 127.0.0.1 -d '"$1"' -X -q -v ON_ERROR_STOP=1 '"$mflags"' -f /work/migration.run.sql >/dev/null 2>&1; e=$(date +%s%N); echo $(( (e - s) / 1000000 ))'
}
small_ms=$(time_on small)
docker exec "$DB_NAME" psql -U postgres -d postgres -h 127.0.0.1 -X -q -c "CREATE DATABASE big TEMPLATE base" >/dev/null
big_ms=$(time_on big)
docker exec "$DB_NAME" psql -U postgres -d postgres -h 127.0.0.1 -X -q -c "DROP DATABASE small" -c "DROP DATABASE big" >/dev/null
# Subtract the fixed cost of starting a client and running nothing, then call
# it growing when ten times the rows take at least 3 times as long (and 10 ms
# more): a scan or rewrite does, a catalog-only change does not.
echo "SELECT 1;" > "$DB_WORK/noop.sql"; db_put "$DB_WORK/noop.sql"
base_ms=$(db_sh 'best=999999; for i in 1 2 3; do s=$(date +%s%N); psql -U postgres -h 127.0.0.1 -d t -X -q -f /work/noop.sql >/dev/null 2>&1; e=$(date +%s%N); ms=$(( (e - s) / 1000000 )); [ $ms -lt $best ] && best=$ms; done; echo $best')
net_small=$(( small_ms > base_ms ? small_ms - base_ms : 0 ))
net_big=$(( big_ms > base_ms ? big_ms - base_ms : 0 ))
grows=no
[ "$net_big" -ge $(( net_small * 3 )) ] && [ "$net_big" -ge $(( net_small + 10 )) ] && grows=yes

# One phase: fresh copy of the filled database, traffic, the migration 3 s in.
# Prints: status ms max_read_ms max_write_ms strongest_lock
phase() {
  local blocker=$1
  docker exec "$DB_NAME" psql -U postgres -d postgres -h 127.0.0.1 -X -q \
    -c "DROP DATABASE IF EXISTS run WITH (FORCE)" -c "CREATE DATABASE run TEMPLATE base" >/dev/null
  local mflags=""; [ "$MODE" = single-txn ] && mflags="-1"
  local mark="replay-mark-$blocker-$RANDOM"
  q "DO \$\$ BEGIN RAISE LOG '$mark start'; END \$\$" >/dev/null
  db_sh '
    cd /work && rm -f log-rd* log-wr* locks.txt mig.* done
    P="-U postgres -h 127.0.0.1 -d run -n -c 4 -j 2 -T '"$WINDOW"' --log --aggregate-interval=1"
    pgbench $P -R 200 -f read.sql  --log-prefix=log-rd >/dev/null 2>&1 &
    pgbench $P -R 100 -f write.sql --log-prefix=log-wr >/dev/null 2>&1 &
    if [ '"$blocker"' = 1 ]; then
      psql -U postgres -h 127.0.0.1 -d run -X -q -c "BEGIN; $(for r in '"$(echo "$tlist" | tr -d "'" | tr , ' ')"'; do printf "SELECT 1 FROM %s LIMIT 1; " $r; done) '"$BLOCKER_WRITE"' SELECT pg_sleep('"$BLOCKER_SECS"'); COMMIT;" >/dev/null 2>&1 &
    fi
    sleep 3
    ( while [ ! -f done ]; do
        psql -U postgres -h 127.0.0.1 -d run -X -q -t -A -c "SELECT l.mode FROM pg_locks l JOIN pg_class c ON c.oid = l.relation JOIN pg_stat_activity a ON a.pid = l.pid WHERE a.application_name = '"'migration'"' AND c.relname IN ('"$tlist"')" >> locks.txt 2>/dev/null
        sleep 0.05
      done ) &
    s=$(date +%s%N)
    if PGAPPNAME=migration psql -U postgres -h 127.0.0.1 -d run -X -q -v ON_ERROR_STOP=1 '"$mflags"' -f migration.run.sql >/dev/null 2>mig.err; then st=ok; else st=failed; fi
    e=$(date +%s%N)
    touch done
    echo "$st $(( (e - s) / 1000000 ))" > mig.res
    wait
  ' >/dev/null 2>&1 || true
  local res err rd wr lock
  res=$(db_sh 'cat /work/mig.res')
  err=$(db_sh 'cat /work/mig.err' || true)
  if [ "${res%% *}" = failed ]; then
    if printf '%s' "$err" | grep -q "lock timeout\|canceling statement due to lock timeout"; then res="lock_timeout ${res#* }"
    elif printf '%s' "$err" | grep -qi "cannot run inside a transaction block"; then res="fails_in_transaction ${res#* }"
    fi
    printf '%s\n' "$err" > "$DB_WORK/phase$((blocker + 1)).err"
  fi
  rd=$(db_sh 'cat /work/log-rd.* 2>/dev/null' | awk '{ if ($6 > m) m = $6 } END { printf "%d", m / 1000 }')
  wr=$(db_sh 'cat /work/log-wr.* 2>/dev/null' | awk '{ if ($6 > m) m = $6 } END { printf "%d", m / 1000 }')
  lock=$(db_sh 'cat /work/locks.txt 2>/dev/null' | awk '
    BEGIN { split("AccessShareLock RowShareLock RowExclusiveLock ShareUpdateExclusiveLock ShareLock ShareRowExclusiveLock ExclusiveLock AccessExclusiveLock", o, " "); for (i in o) r[o[i]] = i }
    { if (r[$1] > best) { best = r[$1]; name = $1 } } END { print (name == "" ? "none" : name) }')
  # Longest lock wait of any traffic query (application pgbench) in this phase.
  q "DO \$\$ BEGIN RAISE LOG '$mark end'; END \$\$" >/dev/null
  local felt
  felt=$(docker logs "$DB_NAME" 2>&1 | awk -v m="$mark" '
    index($0, m " start") { on = 1; next }
    index($0, m " end") { on = 0 }
    on && /app=pgbench/ && /acquired/ && match($0, /after [0-9.]+ ms/) {
      v = substr($0, RSTART + 6, RLENGTH - 9) + 0; if (v > mx) mx = v }
    END { printf "%d", mx }')
  echo "$res $rd $wr $lock $felt"
}

log "Phase 1: migration under traffic ($WINDOW s)..."
read -r p1s p1ms p1r p1w p1lock p1felt <<<"$(phase 0)"
log "Phase 2: migration behind a long-running report ($BLOCKER_SECS s)..."
read -r p2s _ p2r p2w p2lock p2felt <<<"$(phase 1)"

# The lock the migration needed: the stronger of what phase 1 saw it hold and
# what phase 2 saw it hold or wait for.
rank() { case "$1" in AccessShareLock) echo 1;; RowShareLock) echo 2;; RowExclusiveLock) echo 3;;
  ShareUpdateExclusiveLock) echo 4;; ShareLock) echo 5;; ShareRowExclusiveLock) echo 6;;
  ExclusiveLock) echo 7;; AccessExclusiveLock) echo 8;; *) echo 0;; esac; }
lock=$p1lock; [ "$(rank "$p2lock")" -gt "$(rank "$lock")" ] && lock=$p2lock
blocks=none                                   # what the lock stops while held
[ "$(rank "$lock")" -ge 5 ] && blocks=writes  # SHARE and up conflict with INSERT/UPDATE/DELETE
[ "$(rank "$lock")" -ge 8 ] && blocks="reads and writes"

worst1=$(( p1r > p1w ? p1r : p1w )); worst2=$(( p2r > p2w ? p2r : p2w ))
# Projection: the longest lock wait a request had in phase 1, scaled
# to the production row count, but only when the migration's run time grows
# with the table. A migration that scans under a weak lock (VALIDATE
# CONSTRAINT) grows too, yet requests barely wait, so it projects to nothing.
felt=$p1felt   # longest lock wait of a traffic query in phase 1, 0 when none waited 10 ms
proj=""
if [ -n "$PROD_ROWS" ] && [ "$blocks" != none ] && [ "$grows" = yes ] && [ "$felt" -gt 0 ]; then
  proj=$(awk -v ms="$felt" -v p="$PROD_ROWS" -v r="$ROWS" 'BEGIN { printf "%.0f", ms / 1000 * p / r }')
fi
verdict=safe
if [ "$p1s" != ok ]; then verdict=fails
elif [ "$p1felt" -gt 1000 ] || { [ -n "$proj" ] && [ "$proj" -ge 1 ]; } \
     || { [ -z "$PROD_ROWS" ] && [ "$blocks" != none ] && [ "$grows" = yes ] && [ "$felt" -gt 0 ]; }; then verdict=blocks-traffic
# "A few seconds" of lock_timeout is what pg-online-migrations asks for, so a
# wait up to 5 s behind the long transaction passes; without lock_timeout the
# queue lasts until the transaction ends (about BLOCKER_SECS - 3 s).
elif [ "$p2felt" -gt 5000 ]; then verdict=lock-queue
fi

if [ "$FORMAT" = csv ]; then
  echo "$RUNNER,$ROWS,$p1s,$p1ms,$p1r,$p1w,$p1felt,$lock,$small_ms,$big_ms,$grows,$p2s,$p2r,$p2w,$proj,$verdict"
  exit 0
fi
cat <<EOF

Migration replay — PostgreSQL $PG_VERSION, $ROWS rows per table, runner: $RUNNER ($MODE)
Traffic: 200 reads/s and 100 writes/s by primary key on: $(echo "$tlist" | tr -d "'")

Phase 1, under traffic
  migration:          $p1s in $p1ms ms
  lock it needs:      $lock (blocks $blocks while held)
  run time:           $small_ms ms at $SMALL_ROWS rows, $big_ms ms at $ROWS rows (grows with the table: $grows)
  worst read:         $p1r ms
  worst write:        $p1w ms
  longest lock wait:  $p1felt ms (requests that waited on a lock for more than 10 ms)
Phase 2, behind a $BLOCKER_SECS s report
  migration:          $p2s
  worst read:         $p2r ms
  worst write:        $p2w ms
  longest lock wait:  $p2felt ms
EOF
[ -n "$proj" ] && echo "  projection:         $blocks blocked for about $proj s at $PROD_ROWS rows (the $felt ms requests waited here, scaled to the table)"
for f in "$DB_WORK"/phase*.err; do [ -f "$f" ] && { echo; echo "Error ($(basename "$f" .err)):"; sed 's/^/  /' "$f"; }; done
echo
case "$verdict" in
  safe) echo "Verdict: safe. No request waited on its lock long enough to matter at this size or the projected one, and behind a long transaction requests waited at most 5 s." ;;
  fails) echo "Verdict: fails. The migration did not complete under this runner; see the error." ;;
  blocks-traffic) echo "Verdict: blocks traffic. It holds $lock, which stops $blocks, for as long as the statement runs ($p1ms ms at $ROWS rows; the longest lock wait of a request was $p1felt ms)." ;;
  lock-queue) echo "Verdict: lock queue. Behind a long transaction, requests waited up to $p2felt ms for the lock the migration queued for: set lock_timeout to a few seconds and retry." ;;
esac
