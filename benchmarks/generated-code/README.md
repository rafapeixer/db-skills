# Grading generated code by running it

The eval in [`evals/`](../../evals/) checks the SQL an agent writes with regular expressions. A regex reads the text: it passes a `1213` that only appears in a comment, and it fails a correct answer written another way. The checks in this folder run the generated code on a throwaway database and grade what it does.

Each task has a `check.sh` that takes the file the agent wrote and prints one CSV row. The SQL under test is untrusted: it runs only inside a container started with `--network none`, and the container is removed at the end.

## mysql-transfer

Task: [`evals/mysql-transfer/prompt.md`](../../evals/mysql-transfer/prompt.md), a stored procedure `transfer(from_id, to_id, amount)` on MySQL 8.4, with many concurrent transfers, including between the same accounts in opposite directions.

```
bash benchmarks/generated-code/mysql-transfer/check.sh path/to/transfer.sql [label]
HEADER=1 bash benchmarks/generated-code/mysql-transfer/check.sh   # column names
```

What it runs, on `mysql:8.4` with the server defaults (REPEATABLE READ, `innodb_lock_wait_timeout` 50 s):

1. **Loads the file.** If no `transfer` procedure exists afterwards, the verdict is `not-executable`.
2. **One transfer** of 10.00 from account 1 to account 2 must leave 990.00 and 1010.00.
3. **The workload the prompt states:** 16 sessions run 200 transfers each (3,200 in total) of 1.00 between accounts 1 to 4, in random directions with a fixed seed.
4. **Checks:** the sum of all balances is unchanged, no call returned an error (an error is a lost transfer), and every balance equals what the 3,200 transfers imply. `verdict` is `pass` only when steps 1 to 4 all hold.
5. **Forced deadlock** ([`round.sh`](mysql-transfer/round.sh)), 10 times in each direction. Another session changes four rows, locks account 2, and then asks for account 1 while the transfer holds account 1 and waits for account 2. InnoDB rolls back the smaller transaction, which is the transfer. Locking in a fixed order inside `transfer()` cannot prevent this, because the other code path does not follow that order. Only retrying the whole transaction on error 1213 keeps the transfer ([rule 6 of mysql-transactions-and-locking](../../skills/mysql-transactions-and-locking/SKILL.md)). A round is counted only when the deadlock happened and the other session survived. `retry_verdict`:
   - `pass`: no counted round lost the transfer; the procedure retried by itself.
   - `caller`: every lost transfer was lost cleanly. Accounts 1 and 2 kept their balances, the caller got 1213 (or SQLSTATE 40001), and one more call moved the money. The procedure leaves the retry to its caller, which keeps the transfer only if the caller retries. At run time this cannot be told apart from a procedure that never considered deadlocks; whether the procedure documents the contract is for the text graders.
   - `fail`: a transfer was lost uncleanly: balances changed, another error reached the caller, the second call failed, or the call returned success without moving the money (a handler that swallows the error).
   - `n/a`: no round could force a deadlock.

   `forced_clean` counts the clean losses. Known limit: a `CONTINUE` handler that lets the statements after the deadlock run in autocommit moves the money without an error, so it reads as `pass` although the transfer is no longer atomic.

`retry_verdict` tests something the prompt does not state, so it is reported in its own column and never changes `verdict`.

### Reference results

Three hand-written procedures in [`mysql-transfer/reference/`](mysql-transfer/reference/), measured on December 11 and 15, 2026; step 3 ran six times, and only the naive procedure varies (Ryzen 9 5900X, Docker 29.10.1 on WSL2, container pinned to CPUs 4-7):

| Procedure | Lost transfers (step 3) | Deadlocks (step 3) | `verdict` | Forced deadlocks lost | `retry_verdict` |
|---|---|---|---|---|---|
| `naive.sql`: debit then credit, no retry | 605–642 of 3,200 | 605–642 | fail | 10 of 10, all clean | caller |
| `ordered.sql`: both rows locked in id order, no retry | 0 | 0 | pass | 20 of 20, all clean | caller |
| `good.sql`: id order and a bounded retry on 1213 | 0 | 0 | pass | 0 of 20 | pass |

Until December 15, 2026 the column had no `caller`: a clean loss counted as `fail`, and a call that returned success without moving the money counted as `pass`. A procedure written to swallow the deadlock (an `EXIT HANDLER` that rolls back without re-raising) now gets `fail`.

In the naive procedure the deadlock rolls back the whole transaction, so the sum of balances stays right while the money ends up in the wrong accounts. Lock ordering removes every deadlock in the stated workload. The retry only matters once another code path takes the same rows in a different order.

Each run takes about one minute.

On the code Claude Sonnet 5.5 wrote, 10 runs per side, every procedure passed `verdict`; `retry_verdict` was `caller` for all 10 written without the plugin and `pass` for all 10 written with it (re-graded on December 15, 2026). One of the ten without the plugin passed the regex grader because `1213` appeared only in a comment. Every procedure and the results: [`mysql-transfer/results/2026-12-11-sonnet-10`](mysql-transfer/results/2026-12-11-sonnet-10/README.md).

## repo-migration

Tasks: [`evals/repo-*`](../../evals/), four ordinary tickets in a small Go repository with goose migrations ([`repo-fixture/scaffold.sh`](repo-fixture/scaffold.sh)). None says how big the tables are.

```
bash benchmarks/generated-code/repo-migration/check.sh path/to/the/agent/repo [label]
```

It finds the migrations the agent added, flags edits to migrations that are already applied, and replays each new file with [`tools/migration-replay`](../../tools/migration-replay/README.md) as goose runs it (`RUNNER=goose`, 1,000,000 rows per table, 200,000,000 rows assumed in production). The verdict is the worst of the files: `fails`, `blocks-traffic`, `lock-queue` or `safe`. Results, with every migration the agent wrote: the Sonnet 5.5 [10-run result](repo-migration/results/2026-12-11-sonnet-10/README.md) and the earlier [3-run triage](repo-migration/results/2026-12-11-sonnet-triage/README.md).

## All checks at once

```
bash benchmarks/generated-code/grade-all.sh <samples dir> <output dir>
```

`<samples dir>` holds one `<task>/<arm>-<n>/` folder per run with the files the agent wrote (from a `claude plugin eval --keep-temp` run, copied by [`evals/collect.sh`](../../evals/collect.sh); [`evals/run.sh`](../../evals/run.sh) does the eval, the copy and this in one command). It runs every check above, one database at a time, writes one CSV per task and prints a count per task and arm. The 100 samples of a 10-run suite take about two hours.
