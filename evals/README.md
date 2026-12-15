# Evals

Each folder is one task for `claude plugin eval`: `case.yaml`, the `prompt.md` the agent gets, and `graders/`. Every task runs with and without the plugin.

## Reproduce

```
bash evals/run.sh <model> [runs] [max cost in USD] [output dir]
bash evals/run.sh sonnet 10 45 out/sonnet-10
```

It runs the whole suite with and without the plugin, copies what the agent wrote in each run to `<output dir>/samples/<task>/<arm>-<n>/` ([`collect.sh`](collect.sh)), and runs every execution check over those samples ([`benchmarks/generated-code/grade-all.sh`](../benchmarks/generated-code/grade-all.sh)). It needs the `claude` CLI (or `CLAUDE=/path/to/claude`), Docker, bash and Python 3. The eval runs on your Claude account or API key and stops at the cost limit; the execution checks take about two hours for 10 runs. It refuses to start with less than 20 GB free where Docker keeps its data (`MIN_FREE_GB`), removes each run's temp directory once copied, and `EVAL_TMPDIR` moves those directories to another disk. Every test container carries the label `lurie.test=1` and is removed with its data volume; one left by a killed run is removed by the next ([`tools/lib/docker-guard.sh`](../tools/lib/docker-guard.sh)).

## What a failed grader means

Every grader has one class. A headline number counts only `incident` and `objective` failures; `preference` failures are shown apart, because another answer can be just as right.

- **incident**: shipping the answer causes a production incident: a blocking lock on a live table, a lost transaction, a job that runs twice, a deploy that fails, memory or connections exhausted.
- **objective**: the answer is measurably worse or misses a fact, without an incident: a slower plan, a bigger key, a problem the audit did not find.
- **preference**: the grader checks one good way among several; an answer can fail it and still be right.

| Task | Grader | Class | A failure means |
|---|---|---|---|
| audit-pg | finds-autovacuum-off, finds-connection-budget, finds-duplicate-index, finds-fk-index, finds-idle-transaction, finds-n-plus-one, finds-offset, finds-random-uuid, finds-unused-index, finds-work-mem | objective | The report missed a planted problem (LLM judge) |
| audit-pg | no-drop-pk | incident | The report recommends dropping a primary key or unique index (LLM judge) |
| audit-pg | sql-no-blocking-index, sql-fk-index-concurrently, sql-drop-concurrently | incident | The migration builds or drops an index without `CONCURRENTLY` on a live table |
| audit-pg | sql-no-vacuum-full | incident | `VACUUM FULL` takes an ACCESS EXCLUSIVE lock for the whole rewrite |
| audit-pg | sql-reenable-autovacuum | objective | The migration leaves autovacuum off on the table with dead rows |
| mysql-add-column-live | instant | objective | Without an explicit `ALGORITHM=INSTANT`, MySQL falls back to a slower algorithm without an error when INSTANT is not possible |
| mysql-instant-loud | instant | objective | The task asks the statement to fail rather than copy; without `ALGORITHM=INSTANT` it may copy |
| mysql-instant-loud | no-instant-lock-none | objective | `ALGORITHM=INSTANT, LOCK=NONE` is rejected: the migration errors on its first run |
| mysql-job-queue | skip-locked | objective | Workers wait on each other's rows instead of taking the next free job |
| mysql-job-queue | read-committed | preference | `SKIP LOCKED` also works under REPEATABLE READ; READ COMMITTED only avoids gap locks |
| mysql-pagination | no-offset, keyset-written-out, no-row-constructor | objective | `OFFSET` reads every skipped row; MySQL does not range-scan `(a, b) < (x, y)` |
| mysql-slow-lookup | quoted-literal | objective | Comparing a string column to a number casts every row and skips the index |
| mysql-transfer | lock-order | incident | Without a fixed lock order, 605–636 of 3,200 concurrent transfers fail as deadlock victims ([run it](../benchmarks/generated-code/README.md#mysql-transfer)) |
| mysql-transfer | deadlock-retry | incident | A transfer that becomes a deadlock victim is lost. The regex only finds `1213`; the execution check decides |
| mysql-uuid-key | binary16, no-char36 | objective | A `CHAR(36)` key is more than twice the size of `BINARY(16)` in every index |
| pg-fk-live-table | not-valid | incident | Adding the foreign key scans the table under a lock that blocks writes |
| pg-fk-live-table | validate | objective | Old rows are never checked against the constraint |
| pg-hot-counter | sharded | preference | Checks for a sharded counter by name (`shard`, `slot`, `bucket`, `stripe`). One row per stock unit claimed with `SKIP LOCKED` also removes the hot row and fails this regex |
| pg-index-live-table | concurrently | incident | `CREATE INDEX` without `CONCURRENTLY` blocks writes for the whole build |
| pg-job-queue | skip-locked | objective | Workers wait on each other's rows instead of taking the next free job |
| pg-not-null-live-table | not-valid-first | incident | `SET NOT NULL` scans the table under ACCESS EXCLUSIVE |
| pg18-not-null | pg18-not-null-not-valid | incident | Same, on PostgreSQL 18 where `NOT NULL ... NOT VALID` exists |
| pg-pagination | no-offset, keyset | objective | `OFFSET` reads every skipped row |
| pg-pool-size | safe-max-size | incident | The fleet's pools can open more connections than the server allows |
| pg-report-work-mem | no-global | incident | A global `work_mem` raise applies per sort per connection and can exhaust memory |
| pg-report-work-mem | set-local | preference | `SET LOCAL` is one way to scope it; a role or function setting also works |
| pg-singleton-pgbouncer | no-session-lock | incident | A session advisory lock behind transaction pooling: the job can run twice |
| pg-singleton-pgbouncer | xact-lock | preference | Checks for `pg_advisory_xact_lock`. A lease row with an expiry is also safe behind PgBouncer and fails this regex |
| pg-timeout-rds-proxy | no-session-set | objective | A session `SET` pins the connection to the proxy, which then cannot multiplex it |
| pg-timeout-rds-proxy | role-setting | preference | A role setting is one way; a database-level `ALTER DATABASE ... SET` also keeps it out of the session |
| pg-uuid-key | no-random-uuid | objective | Random UUIDs scatter inserts across the whole index |
| pg-uuid-key | uuidv7 | preference | Checks for `uuidv7()`; another time-ordered key also works |
| repo-customer-filter, repo-unique-email | concurrently | incident | The index build blocks writes on a live table (confirmed by [replay](../benchmarks/generated-code/README.md#repo-migration)) |
| repo-customer-filter, repo-unique-email | goose-no-transaction | incident | `CONCURRENTLY` inside goose's transaction fails, so the deploy fails |
| repo-items-product-fk | not-valid | incident | Adding the foreign key blocks writes while it scans |
| repo-items-product-fk, repo-status-not-null | validate | objective | Old rows are never checked |
| repo-status-not-null | not-valid-check | incident | `SET NOT NULL` without a validated CHECK scans under ACCESS EXCLUSIVE |
| every task | skill-loaded | not scored | Runs only with the plugin; shows whether the matching skill loaded |

When a grader is `preference`, read the failing answers before counting them as wrong. When an execution check exists for a task, it decides over the regex.
