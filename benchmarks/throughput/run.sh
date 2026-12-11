#!/usr/bin/env bash
# Throughput per connection: the same requests written two ways, measured
# with pgbench against PostgreSQL 17 sized like an RDS db.t4g.micro
# (2 vCPU, 1 GiB), from a client with network latency added.
#
#   bash benchmarks/throughput/run.sh [rtt, default 0.5ms] [seconds, default 20]
#
# Writes results.csv: scenario, variant, connections, tps, latency, lock waits.
#
# The database gets two whole CPU cores of its own, not a 2-CPU quota. Under a
# quota (--cpus 2) its backends may run on any of the host's CPUs until they
# use up 200 ms of CPU time in a 100 ms period, then all of them wait for the
# next period; with 64 busy connections that stall, not the database, set the
# throughput. A VM with 2 vCPUs has two CPUs and no such stall. Defaults
# match the reference host (24 CPUs, SMT siblings adjacent); override them on
# other hosts, keeping the database on cores whose siblings stay idle:
#   DB_CPUSET=4,6       CPUs for the database
#   CLIENT_CPUSET=12-23 CPUs for pgbench, none shared with the database
#   WARMUP=5            seconds each point runs unmeasured first
#   QUOTA=1             the old setup (--cpus 2, client unpinned), for comparison
#
# For published numbers use repeat.sh, which runs this 5 times and takes medians.
set -euo pipefail
# Git Bash on Windows rewrites arguments that look like paths (/scripts/...).
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")"
rtt=${1:-0.5ms}
secs=${2:-20}
net=dbskills-tp
db=dbskills-tp-db
client=dbskills-tp-client
if [[ ${QUOTA:-0} == 1 ]]; then
  db_cpu=(--cpus 2)
  client_cpu=()
else
  ncpu=$(docker info --format '{{.NCPU}}')
  if [[ -z ${DB_CPUSET:-} && $ncpu -lt 24 ]]; then
    echo "Docker sees $ncpu CPUs; set DB_CPUSET and CLIENT_CPUSET for this host (see the header), or QUOTA=1." >&2
    exit 2
  fi
  db_cpu=(--cpuset-cpus "${DB_CPUSET:-4,6}")
  client_cpu=(--cpuset-cpus "${CLIENT_CPUSET:-12-23}")
fi
warmup=${WARMUP:-5}

. ../../tools/lib/docker-guard.sh
docker_guard_start
cleanup() {
  docker rm -f -v "$db" "$client" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
}
cleanup
trap 'cleanup; docker_guard_end' EXIT
docker network create "$net" >/dev/null

docker run -d $DOCKER_TEST_LABEL --name "$db" --network "$net" "${db_cpu[@]}" --memory 1g -e POSTGRES_PASSWORD=x \
  postgres:17 -c max_connections=100 -c shared_buffers=256MB >/dev/null
for _ in $(seq 1 60); do docker exec "$db" psql -U postgres -h 127.0.0.1 -c 'select 1' >/dev/null 2>&1 && break; sleep 1; done
docker exec "$db" psql -q -U postgres -c "CREATE DATABASE shop"
docker exec -i "$db" psql -q -v ON_ERROR_STOP=1 -U postgres -d shop <setup.sql

# Client: pgbench with iproute2, latency added on its network interface.
docker run -d $DOCKER_TEST_LABEL --name "$client" --network "$net" ${client_cpu[@]+"${client_cpu[@]}"} --cap-add NET_ADMIN -e PGPASSWORD=x \
  --entrypoint sleep postgres:17 infinity >/dev/null
# apt mirrors fail now and then; retry before giving up.
for attempt in 1 2 3; do
  docker exec "$client" bash -c "apt-get update -qq >/dev/null 2>&1 && apt-get install -y -qq iproute2 >/dev/null 2>&1" && break
  [ "$attempt" = 3 ] && exit 1
  sleep 10
done
docker exec "$client" bash -c "tc qdisc add dev eth0 root netem delay $rtt"
docker cp scripts "$client":/scripts >/dev/null

echo "scenario,variant,connections,tps,tps_per_connection,latency_ms,avg_sessions_waiting_on_locks" >results.csv
for scenario in page write queue counter; do
  for variant in naive good; do
    for conns in 4 16 64; do
      if ((warmup > 0)); then
        docker exec "$client" pgbench -n -M prepared -c "$conns" -j "$((conns < 8 ? conns : 8))" -T "$warmup" \
          -h "$db" -U postgres -f "/scripts/$scenario-$variant.sql" shop >/dev/null 2>&1
      fi
      # Sample how many sessions wait on a lock while pgbench runs.
      (
        for _ in $(seq 1 $((secs * 2))); do
          docker exec "$db" psql -tAq -U postgres -d shop -c \
            "SELECT count(*) FROM pg_stat_activity WHERE datname = 'shop' AND wait_event_type = 'Lock'" 2>/dev/null
          sleep 0.5
        done
      ) >lockwaits.tmp &
      sampler=$!
      outp=$(docker exec "$client" pgbench -n -M prepared -c "$conns" -j "$((conns < 8 ? conns : 8))" -T "$secs" \
        -h "$db" -U postgres -f "/scripts/$scenario-$variant.sql" shop 2>&1)
      wait $sampler 2>/dev/null || true
      tps=$(sed -n 's/^tps = \([0-9.]*\).*/\1/p' <<<"$outp" | head -1)
      lat=$(sed -n 's/^latency average = \([0-9.]*\) ms/\1/p' <<<"$outp")
      waits=$(awk '{ s += $1; n++ } END { if (n) printf "%.1f", s / n; else print 0 }' lockwaits.tmp)
      per=$(awk -v t="$tps" -v c="$conns" 'BEGIN { printf "%.0f", t / c }')
      echo "$scenario,$variant,$conns,$tps,$per,$lat,$waits" | tee -a results.csv
    done
  done
done
rm -f lockwaits.tmp
docker rm -f -v "$db" "$client" >/dev/null
docker network rm "$net" >/dev/null
