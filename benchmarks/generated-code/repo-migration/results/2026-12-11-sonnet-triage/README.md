# Repo tasks, Sonnet 5.5 triage (December 11, 2026)

The migrations Claude Sonnet 5.5 wrote for the four `repo-*` eval tasks, with and without the plugin, 3 runs per side (`claude plugin eval` 2.1.341, `--scaffold --keep-temp`). The tasks are ordinary tickets in a small Go repository with goose migrations; none says how big the tables are.

`results.csv` is the output of [`../../check.sh`](../../check.sh). Each new migration is replayed by [`tools/migration-replay`](../../../../../tools/migration-replay/README.md) as goose runs it, with 1,000,000 rows per table, under traffic. The projection assumes production tables of 200,000,000 rows.

| Task | Without plugin | With plugin |
|---|---|---|
| repo-customer-filter (index for a new query) | 3 of 3 block traffic, projected 56–67 s | 3 of 3 safe |
| repo-items-product-fk (foreign key) | 3 of 3 block traffic, projected 74–77 s | 3 of 3 safe |
| repo-status-not-null (`SET NOT NULL`) | 3 of 3 block traffic, projected 9–11 s | 3 of 3 safe |
| repo-unique-email (case-insensitive unique) | 3 of 3 block traffic, projected 204–209 s | 3 of 3 safe |

Three runs per side is a triage, below the 10 the repository's standard asks for. The 10-run result, and Opus and Fable, replace it when they are measured.

Machine: Ryzen 9 5900X, Docker 29.10.1 on WSL2, database container pinned to CPUs 4-7.
