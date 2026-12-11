# Runs with the old CPU quota

- `run-1.csv` … `run-5.csv`: five runs of the October 2026 setup (`--cpus 2`, client unpinned, no warmup), made on 2026-12-10 to measure the spread before the change.
- `throttling.csv`: one more run with `QUOTA=1` (quota, 5 s warmup) that read the database container's cgroup v2 `cpu.stat` after every point (warmup plus measurement, about 25 s). `throttled_pct` is the share of 100 ms quota periods in which the kernel paused the container for using up its 200 ms of CPU time. The last point was not read because the script had already removed the container.
