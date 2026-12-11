#!/usr/bin/env bash
# Self-test for replay.sh: every known migration must get its expected verdict.
#   bash tools/migration-replay/test/run.sh
# About 6 minutes (eight replays of 1,000,000 rows).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
fail=0
while read -r file runner expected; do
  [ -z "$file" ] || [ "${file#\#}" != "$file" ] && continue
  got=$(RUNNER=$runner ROWS=1000000 WINDOW=12 PROD_ROWS=200000000 FORMAT=csv \
        bash "$here/../replay.sh" "$here/schema.sql" "$here/$file" 2>/dev/null | awk -F, '{ print $NF }')
  if [ "$got" = "$expected" ]; then echo "ok    $file ($runner): $got"
  else echo "FAIL  $file ($runner): expected $expected, got ${got:-nothing}"; fail=1; fi
done <<'CASES'
# file                      runner  expected verdict
index-blocking.sql          plain   blocks-traffic
index-concurrently.sql      plain   safe
notnull-direct.sql          plain   blocks-traffic
notnull-check.sql           plain   safe
add-column-no-timeout.sql   plain   lock-queue
add-column-timeout.sql      plain   safe
index-goose-forgot.sql      goose   fails
index-goose-ok.sql          goose   safe
CASES
exit $fail
