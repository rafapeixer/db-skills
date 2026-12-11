---
name: db-migration-replay
description: Use when the user asks whether a PostgreSQL migration is safe to deploy, will lock a table, or will take production down, or wants proof before running it. Runs the migration against a throwaway local copy of the schema with synthetic rows and live read/write traffic, measures how long requests wait and which lock it takes, projects that to the production table size, and proposes a safer migration that it replays again. Never connects to the user's database except for an optional read-only row count.
disable-model-invocation: true
argument-hint: "<migration file> [schema file or migrations folder] [env var holding a read-only connection string, for row counts]"
metadata:
  verified: 2026-12-11
---

# Replay a migration before production

## Purpose

The user gets a measured answer to "can I deploy this migration?", not an opinion. The migration runs inside a disposable PostgreSQL container that has the user's schema, one million synthetic rows per table and steady read and write traffic by primary key. The report says how long reads and writes waited, which lock the migration took, whether its cost grows with the table, what that means at the production row count, and whether it queues every query behind a long-running transaction. When the verdict is not `safe`, the user also gets a rewritten migration and its replay, so the fix comes with its own evidence.

## Safety

- **The user's database is never touched by the replay.** It runs in a local Docker container started with `--network none`, filled with generated rows, and removed at the end. No production data is copied.
- **The migration under test is untrusted code** and only ever runs inside that container.
- **The optional row count is read-only.** It runs `queries/pg/01-table-sizes.sql`, which reads `pg_class` estimates, with the read-only role from `skills/db-audit/setup/pg-audit-role.sql`. Run `skills/db-audit/queries/pg/00-session.sql` first and stop under the same conditions as `/db-skills:db-audit`. Skip the count if the user has no such role; ask for the row count instead.
- **Ask before running the replay.** It needs Docker, pulls `postgres:<version>` the first time, uses about 2 GB of memory and takes about a minute.
- **Apply nothing.** The proposed migration is a file for the user to review.

## Steps

1. **Find the migration and the runner.** Take the file the user named, or the newest file in the migrations folder. Pick `RUNNER` from the tool that will run it:
   - `goose` when the file has `-- +goose Up` (it runs in a transaction unless the file has `-- +goose NO TRANSACTION`);
   - `single-txn` for tools that wrap each migration in a transaction: Rails, Django, Alembic, Flyway and Liquibase by default, `psql -1`;
   - `plain` for `psql -f` or tools that run statement by statement.
   Say which runner you chose and why: a migration that passes under `plain` can fail under `single-txn` (`CREATE INDEX CONCURRENTLY cannot run inside a transaction block`).
2. **Build the schema file** that exists before the migration: the repository's schema dump (`db/structure.sql`, `schema.sql`) if it is current, otherwise every earlier migration's up step in order, or `pg_dump --schema-only` output the user provides. Leave out the migration under test.
3. **Get the production size** of the tables the migration touches: `queries/pg/01-table-sizes.sql` with the read-only role, or the number the user gives. Use the largest as `PROD_ROWS`.
4. **Replay:**
   ```bash
   RUNNER=<runner> PROD_ROWS=<rows> PG_VERSION=<major> \
     bash "${CLAUDE_PLUGIN_ROOT}/tools/migration-replay/replay.sh" schema.sql migration.sql
   ```
   Use the user's PostgreSQL major version (default 17).
5. **Explain the verdict** with the rules of [pg-online-migrations](../pg-online-migrations/SKILL.md):
   - `fails`: the migration did not run under that runner. Show the error and the fix (for goose, `-- +goose NO TRANSACTION`; for Rails, `disable_ddl_transaction!`; for Django, `atomic = False`).
   - `blocks-traffic`: the lock it holds stops writes (or reads and writes) while the statement scans or rewrites the table. Give the projected seconds at `PROD_ROWS` and the rule that avoids it.
   - `lock-queue`: behind a long transaction the migration waited for its lock and every query queued behind it. The fix is `SET lock_timeout` plus a retry.
   - `safe`: no request waited more than 1 s. Mention anything the replay cannot see (see below).
6. **Rewrite and replay again.** For any verdict but `safe`, write the safer migration, replay it with the same options, and show both results side by side.

## Output

```
Migration: db/migrations/20261211_add_status_not_null.sql (runner: goose, in a transaction)
Production size: orders ≈ 200,000,000 rows (pg_class estimate)

                        Your migration          Proposed migration
Verdict                 blocks-traffic          safe
Lock it needs           AccessExclusiveLock     AccessExclusiveLock, for ms only
Worst read / write      48 ms / 42 ms           1 ms / 3 ms
Projected at 200M rows  reads and writes        nothing measurable
                        blocked ≈ 11 s
Behind a long report    queued 5 s              gave up after 2 s (lock_timeout)

Why: SET NOT NULL scans the whole table under ACCESS EXCLUSIVE
(pg-online-migrations rule 5). The proposed file adds CHECK (status IS NOT NULL)
NOT VALID, validates it under SHARE UPDATE EXCLUSIVE, then SET NOT NULL skips the scan.
Proposed file: db/migrations/20261211_add_status_not_null.sql (diff below)
```

End with what the replay does not cover, when it applies: disk space for a rewrite, replication lag, triggers that call other systems, and data that differs from one synthetic value per row.

## When not to use

- **MySQL migrations:** not supported yet; use [mysql-online-ddl](../mysql-online-ddl/SKILL.md) and state `ALGORITHM` and `LOCK` so MySQL refuses an unsafe change.
- **Data backfills and long jobs:** the replay measures locks and waits, not whether a batch job is correctly sized; see [pg-vacuum-and-bloat](../pg-vacuum-and-bloat/SKILL.md) for mass updates and deletes.
- **No Docker on the machine:** review the migration against [pg-online-migrations](../pg-online-migrations/SKILL.md) instead and say that nothing was measured.
- **Tables without a single integer primary key** get no traffic, so their blocking is not measured; say so in the report.
