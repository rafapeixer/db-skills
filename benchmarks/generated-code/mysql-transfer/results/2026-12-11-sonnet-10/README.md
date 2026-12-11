# mysql-transfer, Sonnet 5.5, 10 runs per side (December 11, 2026)

The `transfer` procedures Claude Sonnet 5.5 wrote for [`evals/mysql-transfer`](../../../../../evals/mysql-transfer/prompt.md), with and without the plugin (`claude plugin eval` 2.1.341, `--keep-temp`). `procedures/<arm>-<n>.sql` is the file the agent wrote; `results.csv` is the output of [`../../check.sh`](../../check.sh) for each one.

| | Without plugin | With plugin |
|---|---|---|
| Regex graders (lock order and retry on 1213) | 1 / 10 | **10 / 10** |
| `verdict`: loads, one transfer, 3,200 concurrent transfers with no error and right balances | 10 / 10 | 10 / 10 |
| `retry_verdict`: transfers lost in 20 forced deadlocks | 20 of 20 lost, in all 10 | **0 lost, in all 10** |

Every procedure locks both rows in id order, so the stated workload causes no deadlock on either side. The difference is the retry. All 10 procedures written without the plugin roll back and re-raise 1213, leaving the retry to a caller the task does not have, so the transfer that InnoDB picks as the deadlock victim is lost. `without-6.sql` is the one that passed the regex: `1213` appears only in a comment ("Callers should retry on 1213/1205"). Running it loses 20 of 20 transfers, like the other nine.

Machine: Ryzen 9 5900X, Docker 29.10.1 on WSL2, database container pinned to CPUs 4-7, `mysql:8.4`.
