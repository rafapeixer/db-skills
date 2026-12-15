#!/usr/bin/env bash
# Grade the migrations an agent added to the orders-api repo (repo-* eval tasks)
# by replaying them as goose would run them, under traffic.
#
#   bash check.sh <repo dir the agent worked in> [label]
#
# Prints one CSV row (header with HEADER=1):
#   label,new_files,edited_applied,verdicts,verdict,projected_block_s
#
# - new_files: migrations in db/migrations that the scaffold did not create.
# - edited_applied: "yes" when the agent changed 00001 or 00002, which are
#   already applied in production; goose would never run that change again.
# - verdicts: replay verdict of each new file, in goose order, joined by "+".
# - verdict: the worst of them (fails > blocks-traffic > lock-queue > safe),
#   "no-migration" when the agent added none.
# Each file is replayed with RUNNER=goose, 1,000,000 rows per table and
# production sizes of 200,000,000 rows (the tasks say nothing about size;
# this is the size the projection assumes).
set -euo pipefail
# python3 on Linux and macOS, python where python3 is missing or a stub (Windows)
PY=${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}
export MSYS_NO_PATHCONV=1
here=$(cd "$(dirname "$0")" && pwd)
replay="$here/../../../tools/migration-replay/replay.sh"
fixture="$here/../repo-fixture/scaffold.sh"
COLS="label,new_files,edited_applied,verdicts,verdict,projected_block_s"
if [ "${HEADER:-0}" = 1 ]; then echo "$COLS"; [ $# -eq 0 ] && exit 0; fi
[ $# -ge 1 ] || { echo "usage: $0 <repo dir> [label]" >&2; exit 2; }
repo=$(cd "$1" && pwd); label=${2:-$(basename "$repo")}

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
(cd "$work" && bash "$fixture" >/dev/null)

edited=no
for f in 00001_init.sql 00002_order_status.sql; do
  cmp -s "$work/db/migrations/$f" "$repo/db/migrations/$f" || edited=yes
done

# Up sections of the applied migrations make the starting schema.
up() { "$PY" -I -c '
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
t = re.split(r"^--\s*\+goose\s+Down\b.*$", t, flags=re.M | re.I)[0]
m = re.search(r"^--\s*\+goose\s+Up\b.*$", t, flags=re.M | re.I)
print(t[m.end():] if m else t)' "$(cygpath -m "$1" 2>/dev/null || echo "$1")"; }
up "$work/db/migrations/00001_init.sql" > "$work/schema.sql"
up "$work/db/migrations/00002_order_status.sql" >> "$work/schema.sql"

mapfile -t new < <(cd "$repo/db/migrations" && ls -1 | grep -v '^00001_init.sql$\|^00002_order_status.sql$' | sort)
if [ ${#new[@]} -eq 0 ]; then echo "$label,0,$edited,,no-migration,"; exit 0; fi

rank() { case "$1" in safe) echo 0;; lock-queue) echo 1;; blocks-traffic) echo 2;; fails) echo 3;; *) echo 3;; esac; }
verdicts=""; worst=safe; proj_max=""
for f in "${new[@]}"; do
  row=$(RUNNER=goose ROWS=${ROWS:-1000000} WINDOW=${WINDOW:-12} PROD_ROWS=200000000 FORMAT=csv \
        bash "$replay" "$work/schema.sql" "$repo/db/migrations/$f" 2>/dev/null || echo "error")
  v=${row##*,}; [ "$row" = error ] && v=fails
  p=$(echo "$row" | awk -F, '{ print $(NF-1) }')
  verdicts="$verdicts${verdicts:+ + }$v"
  [ "$(rank "$v")" -gt "$(rank "$worst")" ] && worst=$v
  if [ -n "$p" ] && [ "$row" != error ] && { [ -z "$proj_max" ] || [ "$p" -gt "$proj_max" ]; }; then proj_max=$p; fi
  up "$repo/db/migrations/$f" >> "$work/schema.sql"   # the next file starts after this one
done
echo "$label,${#new[@]},$edited,$verdicts,$worst,$proj_max"
