# Throughput per connection

The same four API requests written two ways, measured with `pgbench` (the official PostgreSQL benchmark tool) so the result does not depend on an application language.

```bash
bash benchmarks/throughput/repeat.sh pg 5 0.5ms 20   # engine, runs, network RTT, seconds per point
```

`repeat.sh` runs [`run.sh`](run.sh) 5 times, each against a fresh database, and writes the median of every point with its minimum and maximum. One run alone: `bash benchmarks/throughput/run.sh 0.5ms 20`.

- **Database:** PostgreSQL 17 in Docker on **two dedicated CPU cores** and 1 GiB, like an RDS db.t4g.micro (2 vCPU, 1 GiB), `max_connections=100`, `shared_buffers=256MB`. Schema and data: [`setup.sql`](setup.sql) (20,000 customers, 300,000 orders, 900,000 items, 2 million queued jobs).
- **Client:** `pgbench -M prepared` in a separate container, on CPUs the database does not use, with **0.5 ms of network latency** added with `netem`, about what an application sees to a database in the same availability zone. Without it, Docker's near-zero latency would hide the cost of round trips.
- **Each point:** 5 s of warmup, then 20 s measured; 5 runs, median reported.
- **Lock waits:** sessions in `pg_stat_activity` with `wait_event_type = 'Lock'`, sampled every 0.5 s during each run.
- **Scripts:** [`scripts/`](scripts/), one file per request and variant.
- **Host:** AMD Ryzen 9 5900X (12 cores / 24 threads), 64 GB, Docker Desktop 29.10.1 on WSL2. Full record: [`environment.txt`](environment.txt).

## Results (December 2026, median of 5 runs)

| Request | Variant | 4 connections | 16 connections | 64 connections | Latency at 4 | Sessions waiting on locks at 64 |
|---|---|---|---|---|---|---|
| Page of 10 orders with items | N+1, 11 round trips | 589 tps | 2,281 | 2,987 | 6.80 ms | 0 |
| | one LATERAL statement | **6,002** | **18,731** | **18,225** | **0.67 ms** | 0 |
| Create order with 3 items | BEGIN + 4 statements + COMMIT | 926 | 3,240 | 5,394 | 4.32 ms | 0 |
| | one CTE statement | **2,620** | **8,280** | **14,589** | **1.53 ms** | 0 |
| Claim a job | FOR UPDATE, work inside the transaction | 341 | 342 | 335 | 11.7 ms | **44** |
| | FOR UPDATE SKIP LOCKED, work after commit | **1,661** | **3,927** | **4,001** | **2.41 ms** | 0.1 |
| Decrement a hot counter | one row | 1,682 | 1,486 | 1,239 | 2.38 ms | 26.5 |
| | 16 shards | **2,517** | **6,595** | **9,119** | **1.59 ms** | 27.6 |

Raw numbers: [`results.csv`](results.csv) (median, min and max per point) and [`runs/`](runs/) (each run). Between runs, the largest spread (max − min over the median) was 4.6% up to 16 connections and 7.4% at 64. MySQL version: [`mysql/`](mysql/).

## What it shows

- **More volume with fewer connections.** The one-statement page with 4 connections serves 2.0 times what the N+1 page serves with 64.
- **Faster requests.** Removing round trips cut page latency from 6.80 ms to 0.67 ms.
- **No lock queue.** Plain `FOR UPDATE` caps the queue at about 340 claims per second no matter how many connections you add, with 44 of 64 sessions waiting; `SKIP LOCKED` removes the wait and serves 12 times more.
- **The knee depends on the work.** The page and the `SKIP LOCKED` queue stopped gaining at 16 connections, while their latency rose about four times from 16 to 64. Commit-bound writes kept gaining up to 64: the one-statement order went from 8,280 to 14,589 tps and the sharded counter from 6,595 to 9,119. Size the pool by measuring, not by a rule of thumb.

## Correction (December 2026)

The October 2026 version capped the database with a CPU quota (`--cpus 2`), left the client unpinned and ran each point once. It reported that every optimized variant did worse with 64 connections than with 16 (for example the queue fell from 4,994 to 1,095). Repeated with two dedicated cores, most of that drop is gone. With 4 connections the two setups agree (six of eight points within 1%, the largest gap 9%); the large differences appear at 64 connections, where a quota lets the container's backends spread over all host CPUs and then stalls them until the next quota period. A quota run that read the container's cgroup `cpu.stat` after each point found it paused in 75–84% of the 100 ms periods at every 64-connection point except the lock-bound `FOR UPDATE` queue, and in none at 4 connections ([`runs-quota/throttling.csv`](runs-quota/throttling.csv)). Five more runs of the quota setup, made the same day, are in [`runs-quota/`](runs-quota/); it is still available with `QUOTA=1`. See the [CHANGELOG](../../CHANGELOG.md).

## Limits

- One host runs the client and the database, on separate CPU cores. The other threads of the database's two cores are left idle, so each database CPU is a whole core, as on a Graviton RDS instance; the host's other processes still share memory bandwidth and caches.
- The default CPU sets fit the reference host (24 CPUs, SMT siblings numbered next to each other); on another host set `DB_CPUSET` and `CLIENT_CPUSET` (see [`run.sh`](run.sh)).
- `netem` adds latency on the client's egress only, which approximates a round trip.
- A burstable RDS instance (t4g) also has CPU credits; this benchmark does not model them.
