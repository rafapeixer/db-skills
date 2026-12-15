#!/usr/bin/env bash
# Copy what the agent wrote in each run of a `plugin eval --keep-temp` result
# into <result dir>/samples/<case>/<arm>-<n>/, so execution graders can run on
# it, then delete each kept temp directory (they fill the disk otherwise).
#
#   bash evals/collect.sh <result.json>
set -euo pipefail
# python3 on Linux and macOS, python where python3 is missing or a stub (Windows)
PY=${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}
[ $# -eq 1 ] || { echo "usage: $0 <result.json>" >&2; exit 2; }
"$PY" -I - "$1" <<'PY'
import json, os, shutil, sys
res = sys.argv[1]
out = os.path.join(os.path.dirname(res), "samples")
d = json.load(open(res, encoding="utf-8"))
n_files = n_missing = n_removed = 0
for c in d["cases"]:
    for arm, runs in c["arms"].items():
        for i, r in enumerate(runs, 1):
            cwd = os.path.join(os.path.dirname(os.path.dirname(r["tracePath"])), "home", "cwd")
            dst = os.path.join(out, c["name"], f"{arm}-{i}")
            if not os.path.isdir(cwd):
                n_missing += 1
                continue
            shutil.copytree(cwd, dst, dirs_exist_ok=True)
            shutil.copy2(r["tracePath"], os.path.join(dst, "trace.jsonl")) if os.path.exists(r["tracePath"]) else None
            n_files += sum(len(f) for _, _, f in os.walk(dst))
            # The kept temp directory is no longer needed once copied.
            run_dir = os.path.dirname(os.path.dirname(r["tracePath"]))
            if os.path.basename(run_dir).startswith("claude-eval-"):
                shutil.rmtree(run_dir, ignore_errors=True)
                n_removed += 1
print(f"{n_files} file(s) copied to {out}; {n_missing} run(s) had no kept directory; {n_removed} temp directory(ies) removed")
PY
