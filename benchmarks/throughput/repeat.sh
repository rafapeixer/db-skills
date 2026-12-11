#!/usr/bin/env bash
# Runs a throughput benchmark several times, each against a fresh database,
# and publishes the median of every point with its min and max.
#
#   bash benchmarks/throughput/repeat.sh [pg|mysql] [runs, default 5] [rtt, default 0.5ms] [seconds, default 20]
#
# Writes, next to the engine's run.sh: runs/run-N.csv (raw), environment.txt
# and results.csv (median tps, tps per connection, latency and lock waits per
# point, then tps_min, tps_max and runs). Pinning and warmup are run.sh's.
# AGGREGATE_ONLY=1 recomputes results.csv from the runs/ already there.
set -euo pipefail
cd "$(dirname "$0")"
case ${1:-pg} in
  pg) dir=. ;;
  mysql) dir=mysql ;;
  *) echo "engine must be pg or mysql" >&2; exit 2 ;;
esac
runs=${2:-5}
rtt=${3:-0.5ms}
secs=${4:-20}
if [[ ${AGGREGATE_ONLY:-0} != 1 ]]; then
mkdir -p "$dir/runs"
rm -f "$dir"/runs/run-*.csv

{
  echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "commit: $(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "docker: $(docker version --format '{{.Server.Version}}')"
  echo "docker_resources: $(docker info --format 'CPUs={{.NCPU}} Mem={{.MemTotal}} Kernel={{.KernelVersion}} OS={{.OperatingSystem}}')"
  echo "rtt: $rtt   seconds_per_point: $secs   runs: $runs"
  echo "DB_CPUSET=${DB_CPUSET:-default} CLIENT_CPUSET=${CLIENT_CPUSET:-default} WARMUP=${WARMUP:-default} QUOTA=${QUOTA:-0}"
} >"$dir/environment.txt"

for i in $(seq 1 "$runs"); do
  echo "=== run $i of $runs ($(date +%H:%M:%S))"
  bash "$dir/run.sh" "$rtt" "$secs" >/dev/null
  cp "$dir/results.csv" "$dir/runs/run-$i.csv"
done
fi

# median of the numbers on stdin, one per line
median() { sort -g | awk '{ v[NR] = $1 } END { print (NR % 2) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2 }'; }

out="$dir/results.csv"
echo "scenario,variant,connections,tps,tps_per_connection,latency_ms,avg_sessions_waiting_on_locks,tps_min,tps_max,runs" >"$out"
tail -q -n +2 "$dir"/runs/run-1.csv | cut -d, -f1-3 | while IFS= read -r key; do
  rows=$(grep -h "^$key," "$dir"/runs/run-*.csv)
  tps=$(cut -d, -f4 <<<"$rows" | median)
  lat=$(cut -d, -f6 <<<"$rows" | median)
  waits=$(cut -d, -f7 <<<"$rows" | median)
  min=$(cut -d, -f4 <<<"$rows" | sort -g | head -1)
  max=$(cut -d, -f4 <<<"$rows" | sort -g | tail -1)
  n=$(wc -l <<<"$rows" | tr -d ' ')
  conns=${key##*,}
  awk -v k="$key" -v t="$tps" -v c="$conns" -v l="$lat" -v w="$waits" -v lo="$min" -v hi="$max" -v n="$n" \
    'BEGIN { printf "%s,%.0f,%.0f,%.2f,%.1f,%.0f,%.0f,%d\n", k, t, t / c, l, w, lo, hi, n }' >>"$out"
done
cat "$out"
