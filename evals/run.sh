#!/usr/bin/env bash
# Reproduce the eval: the whole suite with and without the plugin, then every
# execution check over what the agent wrote.
#
#   bash evals/run.sh <model> [runs] [max cost in USD] [output dir]
#   bash evals/run.sh sonnet 10 45 out/sonnet-10
#
# Needs the claude CLI (CLAUDE=/path/to/claude to point at one), Docker, bash
# and Python 3. --scaffold runs the repo-* tasks' scaffold.sh, which only
# writes a small Go repository into the eval's temp directory.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[ $# -ge 1 ] || { echo "usage: $0 <model> [runs] [max cost in USD] [output dir]" >&2; exit 2; }
model=$1; runs=${2:-10}; cost=${3:-45}
out=${4:-$repo/evals/results/$(date +%Y-%m-%d)-$model-$runs}
mkdir -p "$out"; out=$(cd "$out" && pwd)
claude=${CLAUDE:-claude}

# Refuse to start without room: the execution checks need Docker, and each run
# of the eval keeps a temp directory until collect.sh copies and removes it.
. "$repo/tools/lib/docker-guard.sh"
docker_guard_start
# EVAL_TMPDIR puts those temp directories on another disk.
if [ -n "${EVAL_TMPDIR:-}" ]; then
  mkdir -p "$EVAL_TMPDIR"; export TMP=$EVAL_TMPDIR TEMP=$EVAL_TMPDIR TMPDIR=$EVAL_TMPDIR
fi

echo "eval: $model, $runs runs per side, at most US\$$cost -> $out"
"$claude" plugin eval "$repo" --runs "$runs" --model "$model" \
  --ablation with-without --max-cost-usd "$cost" --no-publish --keep-temp \
  --trust-plugin --scaffold --allow-tools Write Edit -j 4 --threshold 0 \
  --output-dir "$out" --json "$out/result.json" --report "$out/report.html" \
  > "$out/stdout.txt" 2>&1 || { echo "plugin eval failed, see $out/stdout.txt" >&2; exit 1; }

bash "$repo/evals/collect.sh" "$out/result.json"
bash "$repo/benchmarks/generated-code/grade-all.sh" "$out/samples" "$out/exec" | tee "$out/exec-summary.txt"
echo "report: $out/report.html"
