# Runs with the old CPU quota

- `run-1.csv`, `run-2.csv`: two runs with `QUOTA=1` (`--cpus 2`, client unpinned, 5 s warmup) made on 2026-12-10. They reproduce the October 2026 numbers, including the `SKIP LOCKED` queue at about 300 claims per second with 64 connections.
- `throttling.csv`: the second run, with the database container's cgroup v2 `cpu.stat` read after every point (warmup plus measurement, about 25 s). `throttled_pct` is the share of 100 ms quota periods in which the kernel paused the container for using up its 200 ms of CPU time. The last point was not read because the script had already removed the container.
