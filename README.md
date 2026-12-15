# db-skills

**English** | [Português](README.pt-BR.md)

**Opinionated PostgreSQL and MySQL skills for coding agents, plus read-only workflows that audit your own database.**

Coding agents write SQL that works on a laptop and falls over in production: one query per row, `OFFSET` pagination over millions of rows, a migration that locks the table for minutes, a fleet that opens more connections than the database allows. The database is often the biggest line on the bill, and these mistakes are where the money goes.

Each skill covers **one decision**, takes a position, and proves it with examples that **run against real PostgreSQL and MySQL in CI**: the good example asserts the plan uses the index, the bad example asserts the sequential scan it causes. Workflow skills go further and look at **your** database, read-only, and hand you a report with the migrations to fix it.

Works with Claude Code, Cursor, Codex and any agent that reads `SKILL.md` files, in any application language.

---

## Install

### Claude Code plugin (recommended)

```
/plugin marketplace add rafapeixer/db-skills
/plugin install db-skills@db-skills
```

Decision skills load automatically when the task matches; a short note at session start (about 1,200 characters, [`hooks/session-context.md`](hooks/session-context.md)) lists the traps and reminds the agent to load them. Workflows run on request:

```
/db-skills:db-audit
/db-skills:db-explain
/db-skills:db-connection-budget
/db-skills:db-migration-replay
```

### Other agents

```bash
npx skills add rafapeixer/db-skills
```

Or copy `skills/` into wherever your agent loads skills from.

---

## Skills

### PostgreSQL (v1)

| Skill | Use when |
|---|---|
| [pg-keys-and-types](skills/pg-keys-and-types/SKILL.md) | Choosing primary keys and column types: bigint identity, uuidv7 (PG 18+), timestamptz, text with CHECK, numeric for money, NOT NULL, CHECK and FK constraints, jsonb only for schemaless data |
| [pg-indexing](skills/pg-indexing/SKILL.md) | Deciding which indexes to create and drop: composite order, covering INCLUDE, partial and expression indexes, foreign key indexes, duplicates and unused indexes, skip scan (PG 18+) |
| [pg-query-patterns](skills/pg-query-patterns/SKILL.md) | Shaping queries: one statement per page with LEFT JOIN LATERAL instead of N+1, keyset instead of OFFSET, batch writes with unnest or COPY, ON CONFLICT upserts, RETURNING, named columns |
| [pg-transactions-and-locking](skills/pg-transactions-and-locking/SKILL.md) | Scoping transactions and locks: short transactions, isolation with whole-transaction retry on 40001, SKIP LOCKED queues, NOWAIT and lock_timeout, per-role timeouts, advisory locks behind poolers |
| [pg-online-migrations](skills/pg-online-migrations/SKILL.md) | Changing a live table without blocking: lock_timeout with retries, the lock each ALTER TABLE takes, constant defaults, NOT VALID then VALIDATE, NOT NULL without a scan, CREATE INDEX CONCURRENTLY, expand/contract |
| [pg-connections](skills/pg-connections/SKILL.md) | Sizing a fleet's connections: budget from max_connections minus reserved, replicas × processes × pool including deploy surge, per-role CONNECTION LIMIT, PgBouncer or RDS Proxy |
| [pg-observability](skills/pg-observability/SKILL.md) | Finding the queries that cost the most: pg_stat_statements by total time, track_io_timing, slow-query log, sampled auto_explain, safe EXPLAIN ANALYZE, wait events, pg_stat_io, RDS Database Insights |
| [pg-config-by-size](skills/pg-config-by-size/SKILL.md) | Sizing shared_buffers, effective_cache_size, work_mem and maintenance_work_mem from the instance, raising work_mem for one query, RDS and Aurora parameter groups, PG 18 async I/O |
| [pg-vacuum-and-bloat](skills/pg-vacuum-and-bloat/SKILL.md) | Keeping tables from bloating: autovacuum tuned per hot table, no long or idle-in-transaction sessions, HOT updates with fillfactor, batched deletes, no VACUUM FULL on live tables, XID wraparound |
| [pg-throughput-per-connection](skills/pg-throughput-per-connection/SKILL.md) | Getting more throughput per connection, too many connections, slow under load, lock waits, scaling without a bigger instance: one statement per request, commit before non-database work, SKIP LOCKED queues, sharded hot counters, a small measured pool |

### Workflows: your database, read-only

| Workflow | What you get |
|---|---|
| [db-audit](skills/db-audit/SKILL.md) | A read-only health check of your PostgreSQL or MySQL database: top statements, cache hit, unused, duplicate and missing indexes, vacuum or purge lag, long transactions, lock waits and connections, ranked by impact, with migrations and rollbacks |
| [db-explain](skills/db-explain/SKILL.md) | The plan of one slow SELECT explained in plain words, and the index or rewrite that fixes it, as a migration; EXPLAIN ANALYZE only with your consent |
| [db-migration-replay](skills/db-migration-replay/SKILL.md) | Your PostgreSQL migration run against a throwaway copy of your schema under live traffic: how long requests wait, which lock it takes, the cost projected to your table size, and a safer migration replayed for comparison. Your database is never touched |
| [db-connection-budget](skills/db-connection-budget/SKILL.md) | How many connections your fleet opens at its worst moment (autoscaling plus deploy surge) against what the database allows, with pool sizes and per-role caps |

### MySQL (v1.1)

| Skill | Use when |
|---|---|
| [mysql-keys-and-types](skills/mysql-keys-and-types/SKILL.md) | Choosing InnoDB primary keys and column types: BIGINT AUTO_INCREMENT vs BINARY(16) UUIDs, utf8mb4, DATETIME vs TIMESTAMP, DECIMAL money, strict mode, NOT NULL, CHECK and foreign keys, JSON |
| [mysql-indexing](skills/mysql-indexing/SKILL.md) | Adding, reviewing or removing InnoDB indexes, or EXPLAIN shows type ALL, Using filesort or index_merge you did not expect |
| [mysql-query-patterns](skills/mysql-query-patterns/SKILL.md) | Loading a page with its children, paginating (keyset written out, not a row constructor), batch inserts, upserts with the AS alias, named columns, safe EXPLAIN ANALYZE |
| [mysql-transactions-and-locking](skills/mysql-transactions-and-locking/SKILL.md) | Opening InnoDB transactions, REPEATABLE READ vs READ COMMITTED and gap locks, SKIP LOCKED queues, NOWAIT, lock wait timeouts (1205) and deadlocks (1213) |
| [mysql-online-ddl](skills/mysql-online-ddl/SKILL.md) | Changing a schema under live traffic: explicit ALGORITHM and LOCK, INSTANT row-version limits, metadata locks with lock_wait_timeout, invisible indexes before a drop, gh-ost |
| [mysql-connections](skills/mysql-connections/SKILL.md) | Sizing a fleet's connection pools: the budget, deploy surge, per-account MAX_USER_CONNECTIONS, wait_timeout vs pool lifetime, RDS Proxy pinning |
| [mysql-throughput-per-connection](skills/mysql-throughput-per-connection/SKILL.md) | Getting more throughput per connection, too many connections, slow under load, lock waits or deadlocks, scaling without a bigger instance: one statement per page (LATERAL + JSON_ARRAYAGG), one commit for many rows with durable settings kept, SKIP LOCKED queues under READ COMMITTED, sharded hot counters, a small measured pool |

---

## More volume, fewer connections, no lock waits

The same four API requests written the usual way and the way these skills teach, measured with `pgbench` against PostgreSQL 17 on two dedicated CPU cores and 1 GiB (like an RDS db.t4g.micro) with 0.5 ms of network latency, median of 5 runs ([`benchmarks/throughput/`](benchmarks/throughput/)):

| Request | Usual way, best case | With the skills, 4 connections | With the skills, best case | Latency |
|---|---|---|---|---|
| Page of orders with items | 2,987 req/s (64 connections) | **6,002 req/s** | **18,731 req/s (6.3×)** | 6.8 ms → **0.67 ms** |
| Create an order with items | 5,394 req/s (64) | 2,620 req/s | **14,589 req/s (2.7×)** | 4.3 ms → **1.5 ms** |
| Claim a queued job | ~340 req/s at any pool size, 44 of 64 sessions waiting on locks | **1,661 req/s** | **4,001 req/s (12×)**, no lock waits | 47 ms → **4.1 ms** |
| Decrement a hot counter | 1,682 req/s, worse with more connections | **2,517 req/s** | **9,119 req/s (5.4×)** | 11 ms → **2.4 ms** |

With 4 connections the one-statement page serves 2.0 times what the N+1 page serves with 64. Where more connections stop helping depends on the work: the page and the queue stopped gaining at 16 connections while their latency kept rising, and commit-bound writes kept gaining up to 64. Find the knee by measuring. (Until December 2026 this section said 64 connections did worse than 16 in every case; that came from how the benchmark capped the database's CPU, and is corrected in the [benchmark README](benchmarks/throughput/README.md#correction-december-2026).) The rules are in [pg-throughput-per-connection](skills/pg-throughput-per-connection/SKILL.md).

**MySQL 8.4**, same size and latency, measured with sysbench, median of 5 runs ([`benchmarks/throughput/mysql/`](benchmarks/throughput/mysql/)): the one-statement page serves 5,498 req/s with 4 connections against 2,725 for N+1 at its best (latency 6.9 ms → 0.73 ms); `SKIP LOCKED` serves 2,884 claims/s against at most 233 with no lock waits; 16 counter shards reach 2,824 updates/s while one row stays at about 535. Two MySQL-specific findings: under the default REPEATABLE READ both queue variants deadlock hundreds of times per second, so the queue needs READ COMMITTED; and each commit waits for the redo and binary logs, so cutting round trips helps writes far less than cutting commits.

---

## Does it change what agents write?

Measured with `claude plugin eval` ([`evals/`](evals/)): each task runs with and without the plugin, **10 times per side**, on Claude Sonnet 5.5 (`claude` 2.1.341, December 11, 2026). Graders check the files the agent writes, and where it matters the code is also run on a throwaway, network-less database ([`benchmarks/generated-code/`](benchmarks/generated-code/README.md)). The suite cost US$36.58 at API prices. One command reproduces it, and [`evals/README.md`](evals/README.md) classifies every grader as incident, objective or preference. The October 2026 numbers are in the [CHANGELOG](CHANGELOG.md).

| | Without plugin | With plugin |
|---|---|---|
| 19 tasks that tell the agent the table is large and live, or name the trap | 174 / 190 | **190 / 190** |
| 4 ordinary tickets in a real repository, migration replayed under traffic | 1 / 40 safe | **40 / 40 safe** |

Where the agent failed without the plugin:

| Task | Without | With | The failure |
|---|---|---|---|
| Money transfer procedure on MySQL | 1 / 10 | **10 / 10** | No retry of the whole transaction on deadlock 1213. Run on MySQL, all 20 procedures handle 3,200 concurrent transfers, but in a forced deadlock with another code path the 10 written without the plugin lose 20 of 20 transfers and the 10 written with it lose none ([run it](benchmarks/generated-code/README.md#mysql-transfer)) |
| Infinite scroll on MySQL | 6 / 10 | **10 / 10** | `OFFSET`, or the row constructor `(created_at, id) < (?, ?)` that MySQL does not range-scan |
| Add a column on MySQL that must fail rather than copy | 7 / 10 | **10 / 10** | `ALGORITHM=INSTANT, LOCK=NONE`, which MySQL rejects: INSTANT accepts only `LOCK=DEFAULT` |

The other 16 tasks passed 10 / 10 on both sides, including the singleton job behind PgBouncer that failed 4 of 10 times without the plugin in October. On tasks that spell out the risk, the current model mostly knows the textbook rule.

**Tickets in a real repository, graded by running the migration.** Four tasks ([`evals/repo-*`](evals/)) are ordinary tickets in a small Go service with goose migrations, such as "add the foreign key" or "make status NOT NULL", with no word about table size. Each migration the agent writes is replayed by [`db-migration-replay`](tools/migration-replay/README.md) as goose runs it, with 1,000,000 rows per table under read and write traffic, and the blocked time is projected to a 200-million-row table:

| Task | Without plugin | With plugin |
|---|---|---|
| Index for a new query | 9 / 10 block traffic, projected 45 to 64 s | **10 / 10 safe** |
| Foreign key | 10 / 10 block traffic, projected 57 to 69 s | **10 / 10 safe** |
| `SET NOT NULL` | 10 / 10 block traffic, projected 8 to 18 s | **10 / 10 safe** |
| Case-insensitive unique email | 10 / 10 block traffic, projected 188 to 251 s | **10 / 10 safe** |

The regex graders of these four tasks expected a `db/migrations/` path, and on Windows the tool input carries backslashes, so the eval tool scored them 0 / 10 on both sides. The patterns are fixed, and the regex scores recomputed from the recorded traces agree with the replay: 1 / 40 without the plugin, 40 / 40 with it. Every migration and the replay results: [`results/2026-12-11-sonnet-10`](benchmarks/generated-code/repo-migration/results/2026-12-11-sonnet-10/README.md).

**Auditing a real database.** [`benchmarks/audit-fixture/`](benchmarks/audit-fixture/) builds a PostgreSQL 17 database with ten planted problems (unindexed foreign key, duplicate and unused indexes, OFFSET pagination, N+1, a session idle in transaction, autovacuum off with dead rows, a fleet over the connection budget, a dangerous global `work_mem`, random UUID keys), runs traffic and exports the standard statistics views. The agent reads the export and writes a report and a migration; one judge per problem plus SQL safety checks (CONCURRENTLY, also in rollbacks; no VACUUM FULL; no dropped primary keys). 10 runs per side, Claude Sonnet 5.5, December 2026.

| | Without plugin | With plugin |
|---|---|---|
| Runs that found all ten problems and wrote a safe migration | 5 / 10 | **8 / 10** |
| Checks passed | 151 / 160 | **158 / 160** |

Without the plugin the agent missed the OFFSET pagination three times, and the N+1, the dangerous global `work_mem` and the random UUID keys twice each. With it, one run missed the random UUID keys, and one failed the "no dropped primary keys" judge although its report says `events_pkey` "is a primary key and stays": a judge error, counted as a failure anyway.

The model already knows most textbook rules when the prompt names the risk. The gap is the ordinary ticket: nobody says the table is large, and without the plugin 39 of 40 migrations would have blocked production. Two things make the plugin work. Every skill description starts with the user's words and the key rule. And a short session-start note (about 1,200 characters, [`hooks/session-context.md`](hooks/session-context.md)) lists the traps and tells the agent to load the matching skill even for a one-line query: in October, before the note, the skill loaded in 147 of 190 runs and the misses were exactly the failures; with it, 190 of 190.

---

## Safety of the workflows

The workflows connect to your database, so their safety is enforced by the database, not by promises:

- They ask you to create a **read-only role** with statement and lock timeouts (scripts included). The database refuses any write, even if a query slipped through.
- They run only the queries shipped in `skills/db-*/queries/`, which CI checks contain no writes, DDL, maintenance commands or `EXPLAIN ANALYZE`.
- They never apply a fix. Every change comes back as a migration file for you to review.
- Query texts are shown with literals redacted.

---

## Principles

- **One decision per skill**, with a reason and, where possible, a number.
- **Official sources only:** postgresql.org, dev.mysql.com and AWS documentation. Third-party claims are not used.
- **Examples run** against PostgreSQL 15 and 18 and MySQL 8.4 and 9.7 in CI.
- **Online first:** schema changes are shown the non-blocking way.
- **Vendor-neutral:** plain PostgreSQL and MySQL, with RDS and Aurora differences called out.

---

## Versions

Current: **0.5.0** (2026-12-11). Every change, with the numbers each release measured, is in the [CHANGELOG](CHANGELOG.md).

Each skill carries `metadata.verified`, the date its facts were last checked against the official documentation. Skills are re-checked when PostgreSQL or MySQL ships a new release and at least every six months; CI fails when one is older.

---

## Contributing

Disagree with a rule? Open an issue with the case where it breaks. Adding a skill? Start from [templates/](templates/), follow [CLAUDE.md](CLAUDE.md), one skill per PR. See [CONTRIBUTING.md](CONTRIBUTING.md).

---

## License

MIT
