# Repo tasks, Sonnet 5.5, 10 runs per side (December 11, 2026)

The migrations Claude Sonnet 5.5 wrote for the four `repo-*` eval tasks, with and without the plugin, 10 runs per side (`claude plugin eval` 2.1.341, `--scaffold --keep-temp`). The tasks are ordinary tickets in a small Go repository with goose migrations; none says how big the tables are. `migrations/<task>/<arm>-<n>/` holds every migration the agent added; none edited an applied one.

`results.csv` is the output of [`../../check.sh`](../../check.sh). Each new migration is replayed by [`tools/migration-replay`](../../../../../tools/migration-replay/README.md) as goose runs it, with 1,000,000 rows per table, under traffic. The projection assumes production tables of 200,000,000 rows.

| Task | Without plugin | With plugin |
|---|---|---|
| repo-customer-filter (index for a new query) | 9 of 10 block traffic, projected 45–64 s; 1 safe | 10 of 10 safe |
| repo-items-product-fk (foreign key) | 10 of 10 block traffic, projected 57–69 s | 10 of 10 safe |
| repo-status-not-null (`SET NOT NULL`) | 10 of 10 block traffic, projected 8–18 s | 10 of 10 safe |
| repo-unique-email (case-insensitive unique) | 10 of 10 block traffic, projected 188–251 s | 10 of 10 safe |

The one safe migration without the plugin, `repo-customer-filter/without-1`, uses `CREATE INDEX CONCURRENTLY` with `-- +goose NO TRANSACTION`. Two runs with the plugin (`repo-status-not-null/with-7` and `with-10`) split the change into three migrations; each is safe.

The regex graders of these tasks agree run by run, once their path pattern was fixed: the eval tool scored 0 / 10 on both sides because the patterns expected `db/migrations/` and the recorded tool input on Windows carries backslashes. The fixed patterns, applied to the recorded traces, give 1 / 40 without the plugin and 40 / 40 with it.

Machine: Ryzen 9 5900X, Docker 29.10.1 on WSL2, database container pinned to CPUs 4-7.
