# Migration replay

Run a PostgreSQL migration against a throwaway copy of your schema, under live traffic, and measure what production would feel. The workflow [`db-migration-replay`](../../skills/db-migration-replay/SKILL.md) drives it for you. The eval uses it to grade the migrations agents write ([`benchmarks/generated-code/repo-migration`](../../benchmarks/generated-code/repo-migration/check.sh)).

```bash
RUNNER=goose PROD_ROWS=200000000 bash tools/migration-replay/replay.sh schema.sql migration.sql
HEADER=1 bash tools/migration-replay/replay.sh          # CSV column names
bash tools/migration-replay/test/run.sh                 # self-test, about 6 minutes
```

Needs Docker and Python 3. Nothing connects to your database: everything runs in a local container started with `--network none`, and the container is removed at the end.

## How it measures

1. **Schema and data.** The schema file is loaded into `postgres:$PG_VERSION` (default 17), and every table gets `ROWS` synthetic rows (default 1,000,000). The values follow the row number, so keys stay unique and integer foreign keys point at existing rows. Text columns with a `CHECK (col IN (...))` get the first allowed value ([`fill.sql`](fill.sql)).
2. **Traffic.** pgbench sends 200 reads/s and 100 writes/s by primary key to every table that has a single integer primary key.
3. **Phase 1, the migration's own work.** The migration starts 3 s into the traffic. PostgreSQL logs every lock wait over 10 ms with its exact duration (`log_lock_waits = on`, `deadlock_timeout = 10ms`). The longest wait of a traffic query is the blocking. Lock waits are counted instead of latency because CPU noise can produce latency spikes of tens of milliseconds, but only a lock produces a lock wait.
4. **Does it grow with the table?** The migration is also timed, with no traffic, on a copy with a tenth of the rows, after subtracting the fixed cost of starting a client. A catalog-only change takes the same time at any size. A scan or rewrite takes at least three times as long on ten times the rows.
5. **Projection.** When it grows, the phase-1 lock wait is scaled to `PROD_ROWS`. That assumes the scan time is linear in the row count. Treat it as an order of magnitude, not a prediction.
6. **Phase 2, the lock queue.** A transaction that read every table, like a report, and holds one uncommitted write stays open for `BLOCKER_SECS` (default 15). A migration that needs a lock conflicting with it waits, and every query queues behind the migration, unless the migration set `lock_timeout` and gave up.
7. **The runner.** `plain` runs each statement on its own. `single-txn` wraps the file in one transaction, like Rails, Django, Alembic, Flyway and Liquibase do by default. `goose` runs the Up section in a transaction unless the file has `-- +goose NO TRANSACTION`. A `CREATE INDEX CONCURRENTLY` that works under `plain` fails under the other two.

## Verdicts

| Verdict | Meaning |
|---|---|
| `fails` | The migration did not complete under the runner, for example `CONCURRENTLY` inside a transaction. |
| `blocks-traffic` | It holds a lock that stops writes (SHARE or stronger) or reads and writes (ACCESS EXCLUSIVE) while it scans or rewrites. A traffic query waited on it, and the projection to `PROD_ROWS` is at least 1 s, or a lock wait already passed 1 s. |
| `lock-queue` | Behind a long transaction, a request waited more than 5 s on a lock because the migration queued for its own lock. A `lock_timeout` of a few seconds, as [pg-online-migrations](../../skills/pg-online-migrations/SKILL.md) asks, stays under it. |
| `safe` | None of the above. |

## Self-test

[`test/run.sh`](test/run.sh) replays eight known migrations and checks each verdict. They cover a plain and a concurrent index, `SET NOT NULL` direct and through a validated `CHECK`, `ADD COLUMN` with and without `lock_timeout`, and a concurrent index under goose with and without `NO TRANSACTION`.

## Limits

- Synthetic data: one value pattern per column, no skew, no TOAST-heavy rows. Tables without a single integer primary key get no traffic.
- It does not measure disk space for rewrites, replication lag, WAL volume or triggers that call other systems.
- PostgreSQL only. MySQL online DDL is not covered yet.
