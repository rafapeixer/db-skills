# Changelog

English | [Português](CHANGELOG.pt-BR.md)

All notable changes to this project are recorded here. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/):

- **MAJOR:** a rule changes its position and code that followed it must change.
- **MINOR:** a new skill, workflow, recipe or eval task.
- **PATCH:** facts re-verified, fixes, documentation.

`Measured` lists numbers that changed, before → after, with a link to the evidence.

## [Unreleased]

### Added
- [`evals/run.sh`](evals/run.sh): one command reproduces the eval (the suite with and without the plugin, the copy of what the agent wrote, every execution check). [`evals/README.md`](evals/README.md) classifies every grader as `incident`, `objective` or `preference`; two graders found to fail correct answers (`pg-hot-counter/sharded`, `pg-singleton-pgbouncer/xact-lock`) are `preference`.

### Fixed
- `mysql-transfer` execution check: `retry_verdict` has a new value, `caller`, for a procedure that loses the transfer to a forced deadlock cleanly (balances untouched, 1213 or SQLSTATE 40001 to the caller, a second call succeeds). Before, that counted as `fail`, and a procedure that swallowed the deadlock and returned success without moving the money counted as `pass`; it now gets `fail`. New column `forced_clean`.
- `tools/lib/docker-guard.sh`: test containers carry their owner (`lurie.owner=<host>:<pid>`), so the next run removes a killed run's containers at once, even while they still run, and two runs at once never remove each other's. `test-examples.sh` removes a database that never became ready. CI sets `MIN_FREE_GB=5`.
- `grade-all.sh` no longer fails, or writes a bogus row, when a case has no samples.
- Test containers were removed with `docker rm -f`, which leaves the data volume a database image declares: about 2 GB per migration replay. On the author's machine 448 such volumes held 840 GB inside Docker Desktop's virtual disk and filled the system drive. Every script now removes containers with `-v`; the audit fixture also removes its container at the end.
- [`tools/lib/docker-guard.sh`](tools/lib/docker-guard.sh): every script that starts a test container labels it `lurie.test=1`, removes containers an earlier killed run left, refuses to start with less than 20 GB free where Docker keeps its data (`MIN_FREE_GB`), and warns when a run leaves a volume behind. `evals/collect.sh` deletes each kept eval temp directory once copied.

## [0.5.0] — 2026-12-11

### Added
- Workflow [`db-migration-replay`](skills/db-migration-replay/SKILL.md) and the tool behind it, [`tools/migration-replay/`](tools/migration-replay/replay.sh): runs a PostgreSQL migration against a throwaway local copy of your schema with one million synthetic rows per table and live read/write traffic, measures how long requests wait and which lock it takes, checks whether its cost grows with the table, projects it to your production size, tests it behind a long-running transaction, and emulates your migration runner (plain, one transaction, goose). Your database is never touched. A self-test (`tools/migration-replay/test/run.sh`) checks eight known migrations get the right verdict.
- The session-start note suggests `/db-skills:db-migration-replay` before a PostgreSQL migration ships.
- Four eval tasks that read like ordinary tickets in a small Go repository with goose migrations (`evals/repo-*`: an index for a new query, a foreign key, `SET NOT NULL`, a case-insensitive unique email), with no word about table size. [`benchmarks/generated-code/repo-migration/check.sh`](benchmarks/generated-code/repo-migration/check.sh) replays every migration the agent adds as goose runs it. `validate.sh` checks the four tasks share one repository fixture.
- [`benchmarks/generated-code/`](benchmarks/generated-code/README.md): grades the code an agent writes by running it on a throwaway, network-less database instead of reading it. First task: `mysql-transfer`, with the workload the prompt states (3,200 concurrent transfers) and a forced deadlock that only a retry of the whole transaction survives. Three reference procedures show what each check catches.
- [`benchmarks/generated-code/grade-all.sh`](benchmarks/generated-code/grade-all.sh): runs every execution check over the samples of one eval run and prints a count per task and arm. The 10-run code and replay results are kept in `benchmarks/generated-code/*/results/2026-12-11-sonnet-10/`.

### Fixed
- README: the `mysql-transfer` eval failure said a concurrent transfer "loses money". Running the code shows the sum of balances stays right; the transfer that InnoDB picks as the deadlock victim is lost.
- The regex graders of the four `repo-*` tasks expected a `db/migrations/` path; on Windows the recorded tool input carries backslashes, so they scored 0 / 10 on both sides. The patterns now match `migrations` on any separator.
- `validate.sh` fails when a relative link in a Markdown file points to a file that is not in the repository. The repo-task triage results were git-ignored and their README links were dead on GitHub; `.gitignore` now keeps the published `benchmarks/generated-code/*/results/`.

### Measured
- Eval suite, Claude Sonnet 5.5, 10 runs per side (replaces the October 2026 numbers in the README): the 19 regex tasks 175 / 190 → 174 / 190 without the plugin, 190 / 190 → 190 / 190 with it; `mysql-transfer` 2 / 10 → 1 / 10 without; `mysql-pagination` 8 / 10 → 6 / 10 without; singleton job behind PgBouncer 6 / 10 → 10 / 10 without; the database audit 6 / 10 → 5 / 10 without, 9 / 10 → 8 / 10 with (one with-plugin failure is a judge error). US$36.58 at API prices. [README](README.md#does-it-change-what-agents-write).
- `mysql-transfer`, the generated code run on MySQL: all 20 procedures pass the stated workload; in 20 forced deadlocks the 10 written without the plugin lose 20 of 20 transfers and the 10 written with it lose none. One without-plugin procedure passed the regex with `1213` only in a comment. [`results/2026-12-11-sonnet-10`](benchmarks/generated-code/mysql-transfer/results/2026-12-11-sonnet-10/README.md).
- Repo tasks, 3 → 10 runs per side: without the plugin 12 / 12 → 39 / 40 migrations would block production traffic (projected 8 to 251 s on a 200-million-row table); with it 12 / 12 → 40 / 40 safe. [`results/2026-12-11-sonnet-10`](benchmarks/generated-code/repo-migration/results/2026-12-11-sonnet-10/README.md).
- Repo tasks, Claude Sonnet 5.5, 3 runs per side (triage): without the plugin 12 of 12 migrations would block production traffic (projected 9 to 209 s of blocked requests on a 200-million-row table); with it 12 of 12 ran safely under goose. [`results/2026-12-11-sonnet-triage`](benchmarks/generated-code/repo-migration/results/2026-12-11-sonnet-triage/README.md).
- `mysql-transfer`, reference procedures: debit-then-credit loses 605–636 of 3,200 transfers to deadlocks (four runs); locking both rows in id order loses none, but loses 20 of 20 transfers in a forced deadlock with another code path; adding a bounded retry on 1213 loses 0 of 20. [`benchmarks/generated-code/README.md`](benchmarks/generated-code/README.md#mysql-transfer).

## [0.4.2] — 2026-12-11

### Added
- `CHANGELOG.md` and `CHANGELOG.pt-BR.md`, back-filled from the git history, and a Versions section in both READMEs.
- [`benchmarks/throughput/repeat.sh`](benchmarks/throughput/repeat.sh): runs a throughput benchmark 5 times against fresh databases and publishes the median, minimum and maximum of every point; each run is kept in `runs/`.

### Changed
- `pg-online-migrations` and `pg-vacuum-and-bloat`: the examples now measure `DROP INDEX`, `ADD COLUMN ... NOT NULL`, `ADD UNIQUE`, `VACUUM FULL`, `CLUSTER` and `REINDEX` on PostgreSQL 15 and 18.
- PostgreSQL and MySQL throughput benchmarks: the database runs on two dedicated CPU cores instead of a 2-CPU quota, the client on other cores, each point gets 5 s of warmup, and published numbers are medians of 5 runs. `QUOTA=1` keeps the old setup for comparison.

### Fixed
- The README, the PostgreSQL benchmark README and `pg-throughput-per-connection` said 64 connections gave less throughput than 16 in every case. With dedicated cores that holds only for the hot single row; the page and the queue flatten after 16 connections and commit-bound writes keep gaining up to 64. The drop came from the CPU quota. Rule 5 now says to size the pool from a measured knee, which depends on the work.
- The MySQL benchmark README and `mysql-throughput-per-connection` said the page and the `SKIP LOCKED` queue did better with 16 connections than with 64, the queue falling to 284 claims/s, and blamed a purge backlog. A quota run reproduced the drop (295); with dedicated cores the queue serves 2,884. The cause was the CPU quota. Rule 5 changed the same way as for PostgreSQL.

### Measured
- Run-to-run spread of the PostgreSQL benchmark (max − min over the median, 5 runs): up to 26% → up to 7.4% (up to 4.6% with 4 and 16 connections). Evidence: [`runs-quota/`](benchmarks/throughput/runs-quota/) → [`runs/`](benchmarks/throughput/runs/).
- PostgreSQL, 64 connections, quota → dedicated cores (medians): page 11,453 → 18,225 tps; order 8,087 → 14,589; `SKIP LOCKED` queue 1,178 → 4,001; sharded counter 6,184 → 9,119. With 4 connections the setups agree within 9%. [`results.csv`](benchmarks/throughput/results.csv).
- MySQL, 64 connections, single October quota run → median of 5 runs on dedicated cores: page 5,741 → 11,211 tps; order 3,256 → 5,964; `SKIP LOCKED` queue 284 → 2,884; sharded counter 3,113 → 2,824. Largest run-to-run spread 13.6% (one slow run), all other points ≤5.9%. [`mysql/results.csv`](benchmarks/throughput/mysql/results.csv).
- CPU quota throttling, read from the container's cgroup `cpu.stat`: paused in 0% of 100 ms periods at 4 connections and in 75–84% (PostgreSQL) and 80–90% (MySQL) at the 64-connection points that use CPU. [`runs-quota/throttling.csv`](benchmarks/throughput/runs-quota/throttling.csv), [`mysql/runs-quota/throttling.csv`](benchmarks/throughput/mysql/runs-quota/throttling.csv).
- Headline gains with the skills (PostgreSQL), best case against best case: page 6.9× → 6.3×, order 2.6× → 2.7×, queue 15× → 12×, counter 4× → 5.4×.

## [0.4.1] — 2026-10-18

### Added
- Session-start note ([`hooks/session-context.md`](hooks/session-context.md), about 1,000 characters): lists the traps and tells the agent to load the matching skill even for a one-line query.
- Eval cases for the hot counter and the MySQL job queue.

### Changed
- Evals run 10 times per side instead of 3, and graders ignore SQL comments.
- Two skill descriptions start with the user's task words.

### Fixed
- `db-audit`: the rollback of a dropped index is built `CONCURRENTLY`, so copying it onto a live table does not block writes.
- `mysql-throughput-per-connection`: LF line endings, so the frontmatter parses.
- MySQL tests gate concurrent sessions on user locks instead of fixed sleeps.

### Measured
- Skill loaded when relevant: 147/190 → **190/190** runs with the session-start note; the misses were exactly the failures ([README](README.md#does-it-change-what-agents-write)).
- Eval, 10 runs per side: **175/190 (92%) without the plugin, 190/190 (100%) with it** ([`evals/`](evals/)).
- Audit of a database with ten planted problems, 10 runs per side: 6/10 → **9/10** runs found all ten and wrote a safe migration (at 3 runs it had read 1/3 → 3/3) ([`benchmarks/audit-fixture/`](benchmarks/audit-fixture/)).

## [0.4.0] — 2026-10-18

### Added
- `mysql-throughput-per-connection`: more volume per connection on MySQL, examples tested on 8.4 and 9.7.
- MySQL 8.4 throughput benchmark with sysbench ([`benchmarks/throughput/mysql/`](benchmarks/throughput/mysql/)).

### Fixed
- `mysql-transactions-and-locking`: the history list example is stable on slow CI runners.

### Measured
- MySQL 8.4, 2 vCPU / 1 GiB, 0.5 ms latency: one-statement page 5,108 req/s with 4 connections against 1,743 for N+1 at its best; `SKIP LOCKED` 1,937 claims/s against about 215; 16 counter shards 3,113 updates/s against about 515 for one row.

## [0.3.0] — 2026-10-18

### Added
- `pg-throughput-per-connection`: fewer round trips and short transactions instead of more connections, examples tested on PostgreSQL 15 and 18.
- PostgreSQL throughput benchmark with pgbench at RDS db.t4g.micro size ([`benchmarks/throughput/`](benchmarks/throughput/)).
- 17 with/without-plugin eval cases ([`evals/`](evals/)).
- Audit eval: a PostgreSQL 17 database with ten planted problems ([`benchmarks/audit-fixture/`](benchmarks/audit-fixture/)).

### Changed
- Every skill description starts with the task and its key rule.

### Measured
- PostgreSQL 17, 2 vCPU / 1 GiB, 0.5 ms latency: with 4 connections the one-statement page serves 3.2× what the N+1 page serves with 64; `SKIP LOCKED` serves 15× the plain `FOR UPDATE` queue with no lock waits.
- First eval, 3 runs per side: 47/51 (92%) without the plugin, 51/51 (100%) with it.

## [0.2.0] — 2026-10-18

### Added
- MySQL decision skills, examples tested on MySQL 8.4 and 9.7: `mysql-keys-and-types`, `mysql-indexing`, `mysql-query-patterns`, `mysql-transactions-and-locking`, `mysql-online-ddl`, `mysql-connections`.
- MySQL `assert_error` helper and a stable `EXPLAIN` JSON layout across 8.4 and 9.x.

## [0.1.0] — 2026-10-18

### Added
- PostgreSQL decision skills, examples tested on PostgreSQL 15 and 18: `pg-keys-and-types`, `pg-indexing`, `pg-query-patterns`, `pg-transactions-and-locking`, `pg-online-migrations`, `pg-connections`, `pg-observability`, `pg-config-by-size`, `pg-vacuum-and-bloat`.
- Read-only workflows for PostgreSQL and MySQL: `db-audit`, `db-explain`, `db-connection-budget`.
- Repository structure, test harness against real databases in Docker, and the plugin manifest.

[Unreleased]: https://github.com/rafapeixer/db-skills/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/rafapeixer/db-skills/compare/v0.4.2...v0.5.0
[0.4.2]: https://github.com/rafapeixer/db-skills/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/rafapeixer/db-skills/releases/tag/v0.4.1
[0.4.0]: https://github.com/rafapeixer/db-skills/commit/0532af1
[0.3.0]: https://github.com/rafapeixer/db-skills/commit/6311e0c
[0.2.0]: https://github.com/rafapeixer/db-skills/commit/160f145
[0.1.0]: https://github.com/rafapeixer/db-skills/commit/a2909b6
