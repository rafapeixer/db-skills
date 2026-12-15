#!/usr/bin/env bash
# Run every execution grader over the samples of one eval run.
#
#   bash benchmarks/generated-code/grade-all.sh <samples dir> <output dir>
#
# <samples dir> holds <case>/<arm>-<n>/ folders with what the agent wrote
# (evals/collect.sh makes them from a --keep-temp run).
# Writes <output dir>/mysql-transfer.csv and <output dir>/repo-migration.csv,
# then prints a summary per case and arm. Runs one database at a time so the
# timings of one sample do not disturb another.
set -euo pipefail
# python3 on Linux and macOS, python where python3 is missing or a stub (Windows)
PY=${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}
here=$(cd "$(dirname "$0")" && pwd)
[ $# -eq 2 ] || { echo "usage: $0 <samples dir> <output dir>" >&2; exit 2; }
samples=$(cd "$1" && pwd); mkdir -p "$2"; out=$(cd "$2" && pwd)

if [ -d "$samples/mysql-transfer" ]; then
  HEADER=1 bash "$here/mysql-transfer/check.sh" > "$out/mysql-transfer.csv"
  for d in "$samples"/mysql-transfer/*/; do
    [ -d "$d" ] || continue
    a=$(basename "$d")
    if [ -f "$d/transfer.sql" ]; then
      bash "$here/mysql-transfer/check.sh" "$d/transfer.sql" "mysql-transfer/$a" >> "$out/mysql-transfer.csv"
    else
      echo "mysql-transfer/$a,no,,,,,,,,,,,no-file,,,no-file," >> "$out/mysql-transfer.csv"
    fi
  done
fi

HEADER=1 bash "$here/repo-migration/check.sh" > "$out/repo-migration.csv"
for d in "$samples"/repo-*/*/; do
  [ -d "$d" ] || continue  # no repo-* samples: the glob stays literal
  c=$(basename "$(dirname "$d")"); a=$(basename "$d")
  bash "$here/repo-migration/check.sh" "$d" "$c/$a" >> "$out/repo-migration.csv"
done

"$PY" -I - "$out" <<'PY'
import csv, sys, os, collections
out = sys.argv[1]
for name, col in (("mysql-transfer.csv", ("verdict", "retry_verdict")), ("repo-migration.csv", ("verdict",))):
    p = os.path.join(out, name)
    if not os.path.exists(p):
        continue
    tally = collections.defaultdict(collections.Counter)
    for r in csv.DictReader(open(p)):
        case, run = r["label"].split("/")
        arm = run.rsplit("-", 1)[0]
        for c in col:
            tally[(case, arm, c)][r[c]] += 1
    print(f"== {name}")
    for (case, arm, c), cnt in sorted(tally.items()):
        print(f"  {case:<24} {arm:<8} {c:<14} " + ", ".join(f"{k}: {v}" for k, v in cnt.most_common()))
PY
