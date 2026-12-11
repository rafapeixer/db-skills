# Throughput per connection (MySQL)

The same four API requests as the [PostgreSQL benchmark](../README.md), written two ways, measured with [sysbench](https://github.com/akopytov/sysbench) 1.0.20 so the result does not depend on an application language.

```bash
bash benchmarks/throughput/repeat.sh mysql 5 0.5ms 20   # engine, runs, network RTT, seconds per point
```

[`repeat.sh`](../repeat.sh) runs [`run.sh`](run.sh) 5 times, each against a fresh database, and writes the median of every point with its minimum and maximum. One run alone: `bash benchmarks/throughput/mysql/run.sh 0.5ms 20`.

- **Database:** MySQL 8.4 in Docker on **two dedicated CPU cores** and 1 GiB, like an RDS db.t4g.micro (2 vCPU, 1 GiB), `max_connections=100`, `innodb_buffer_pool_size=512M`. RDS defaults the buffer pool to 75% of memory (`{DBInstanceClassMemory*3/4}`, where `DBInstanceClassMemory` is already less than the class's memory) and may lower it on micro classes ([RDS parameter formulas](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_ParamValuesRef.html), [RDS troubleshooting](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_Troubleshooting.html#Troubleshooting.FreeableMemory), [buffer pool override](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/MySQL.KnownIssuesAndLimitations.html#MySQL.Concepts.KnownIssuesAndLimitations.innodb-bp-size)); 512 MB holds the whole data set and leaves the container room for connections. Everything else is the 8.4 default: REPEATABLE READ, binary log on, `sync_binlog=1`, `innodb_flush_log_at_trx_commit=1`. TLS is off, as in the PostgreSQL run. Schema and data: [`setup.sql`](setup.sql) (20,000 customers, 300,000 orders, 900,000 items, 2 million queued jobs, InnoDB, `BIGINT AUTO_INCREMENT` keys).
- **Client:** sysbench in a separate Ubuntu 24.04 container, on CPUs the database does not use, with **0.5 ms of network latency** added with `netem`. Statements go through server-side prepared statements (`--db-ps-mode=auto`), except `BEGIN`/`COMMIT` and the first query of the N+1 page (see below).
- **Lock waits:** transactions waiting on a row lock, `COUNT(DISTINCT REQUESTING_ENGINE_TRANSACTION_ID)` from `performance_schema.data_lock_waits`, sampled every 0.5 s during each run.
- **Each point:** 5 s of warmup, then 20 s measured; 5 runs, median reported.
- **Scripts:** [`scripts/`](scripts/), one Lua file per request and variant.
- **Host:** AMD Ryzen 9 5900X (12 cores / 24 threads), 64 GB, Docker Desktop 29.10.1 on WSL2. Full record: [`environment.txt`](environment.txt).

## Results (December 2026, median of 5 runs)

| Request | Variant | 4 connections | 16 connections | 64 connections | Latency at 4 | Transactions waiting on locks at 64 |
|---|---|---|---|---|---|---|
| Page of 10 orders with items | N+1, 11 round trips | 584 tps | 2,221 | 2,725 | 6.85 ms | 0 |
| | one LATERAL statement with `JSON_ARRAYAGG` | **5,498** | **11,681** | **11,211** | **0.73 ms** | 0 |
| Create order with 3 items | BEGIN + 4 INSERTs + COMMIT, 6 round trips | 615 | 1,971 | 4,634 | 6.51 ms | 0 |
| | BEGIN + INSERT + multi-row INSERT + COMMIT, 4 round trips | **675** | **2,375** | **5,964** | **5.93 ms** | 0 |
| Claim a job | FOR UPDATE, work inside the transaction | 233 | 228 | 181 | 17.2 ms | **54** |
| | FOR UPDATE SKIP LOCKED, work after commit | **628** | **1,991** | **2,884** | **6.37 ms** | 0 |
| Decrement a hot counter | one row | 538 | 537 | 534 | 7.43 ms | **58** |
| | 16 shards | **965** | **2,269** | **2,824** | **4.14 ms** | 42 |

Raw numbers: [`results.csv`](results.csv) (median, min and max per point) and [`runs/`](runs/) (each run). Between runs the spread (max − min over the median) was 5.9% or less at every point but one: the page at 64 connections, 13.6%, from one slow run (9,850 tps against 11,211 to 11,378 in the others). No run had deadlocks or lock wait timeouts.

## What it shows

- **More volume with fewer connections.** The one-statement page with 4 connections serves 2.0 times the N+1 page's best (64 connections), and latency drops from 6.85 ms to 0.73 ms.
- **Commits cost more than round trips here.** Cutting the order from 6 to 4 round trips gains 10% at 4 connections and 29% at 64. Each commit waits for the redo log and the binary log to reach disk; on this host one connection doing single-row autocommit `UPDATE`s averaged 2.68 ms, of which 0.5 ms is network. Write throughput still rises at 64 connections because concurrent commits share flushes.
- **No lock queue.** Plain `FOR UPDATE` caps the queue at about 230 claims per second at 4 and 16 connections and falls to 181 at 64, with 54 of 64 transactions waiting; `SKIP LOCKED` has no lock waits and serves 8.7 times more at 16 connections and 16 times more at 64.
- **Sharding a hot row scales; one row does not.** The single counter row stays at about 535 updates per second from 4 to 64 connections; 16 shards reach 2,824 at 64.
- **The knee depends on the work.** The page stopped gaining at 16 connections while its latency rose four times by 64; the writes and the `SKIP LOCKED` queue kept gaining up to 64. Size the pool by measuring.

## Correction (December 2026)

The October 2026 version capped the database with a CPU quota (`--cpus 2`), left the client unpinned and ran each point once. It reported that the page and the `SKIP LOCKED` queue did better with 16 connections than with 64, the queue falling from 1,937 to 284 claims per second, and explained the queue's drop with a purge backlog. A run with the quota setup on the same day, with the new 5 s warmup, reproduced the drop (295 claims per second at 64); with two dedicated cores the queue serves 2,884. Reading the container's cgroup `cpu.stat` after each point of that run showed the kernel pausing it in 80–90% of the 100 ms quota periods at every 64-connection point that was read except the single-row counter (84% for the queue), and in none at 4 connections ([`runs-quota/throttling.csv`](runs-quota/throttling.csv)). The drop came from the CPU quota, not from purge or `SKIP LOCKED`. The quota setup is still available with `QUOTA=1`; its runs are in [`runs-quota/`](runs-quota/). See the [CHANGELOG](../../../CHANGELOG.md).

## Differences from the PostgreSQL scripts

- **Write and claim are not one statement.** MySQL has no `INSERT ... RETURNING`, `UPDATE ... RETURNING` or data-modifying CTE. The order's items use `LAST_INSERT_ID()` on the server (`order_items` has no `AUTO_INCREMENT` column, so the value stays the order's id), and the claim keeps its id in a user variable (`SELECT ... INTO @id`). Both good variants need 4 round trips where PostgreSQL needs 1, which is why the write gain here is small.
- **Both queue variants run under READ COMMITTED**, set per session in the scripts. Under the default REPEATABLE READ, moving a row from `'pending'` to `'done'` in the `(status, id)` index needs an insert-intention lock on a gap that other claimers hold with next-key locks, and workers deadlock. In a separate 20 s run under REPEATABLE READ (October 2026, earlier CPU quota setup), the `SKIP LOCKED` variant served 351, 328 and 5 claims per second at 4, 16 and 64 connections with 310 to 1,504 deadlocks per second, and the plain `FOR UPDATE` variant served 212 at 4 connections with 646 deadlocks per second and stalled at 16 (one `UPDATE` ran for about 5 minutes holding over 100,000 row locks). MySQL has no partial indexes, so the claim uses `(status, id)` instead of an index on pending rows only.
- **The N+1 page reads the order ids for real.** sysbench cannot read rows from a server-side prepared statement, so the first query of the N+1 page uses the text protocol and the 10 item queries use the ids it returned; still 11 round trips. The PostgreSQL N+1 script looks each order up again with `OFFSET` inside each item query.

## Limits

- One host runs the client and the database, on separate CPU cores. The other threads of the database's two cores are left idle, so each database CPU is a whole core, as on a Graviton RDS instance; the host's other processes still share memory bandwidth and caches. On another host set `DB_CPUSET` and `CLIENT_CPUSET` (see [`run.sh`](run.sh)).
- Commit latency depends on the host's disk: Docker Desktop on Windows here, not EBS. Write-heavy numbers will differ on RDS.
- `netem` adds latency on the client's egress only, which approximates a round trip.
- The REPEATABLE READ figures come from one extra run in October 2026, under the earlier CPU quota setup, and are not in `results.csv`; they were not repeated with dedicated cores.
- The numbers are not comparable with the PostgreSQL table: the durability path (binary log plus redo log), the client tool and the round trips per request differ.
