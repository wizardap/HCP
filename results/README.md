# Benchmark Results (`FHCPCS-col` — 1,001 Graphs)

This directory archives the raw distributed `runlim` execution artifacts from the split 1,001-graph FHCP Challenge Set benchmark run:

- **`benchmark_machine1/`**: Graphs `1` to `700` (`700` instances; executed via `./scripts/run_machine1.sh`).
- **`benchmark_machine2/`**: Graphs `701` to `1001` (`301` instances; executed via `./scripts/run_machine2.sh`).

Each subdirectory contains:
- `benchmark_results.csv` — per-graph summary row appended after each run.
- `runlim/graph_<ID>.runlim` — resource monitor telemetry (`1800` seconds wall-clock cutoff, `7168` MB memory limit).
- `tours/graph_<ID>.hcp` — verified TSPLIB tours produced for solved instances.

## Summary of Recorded Archived Runs

These two archived split runs correspond to the separation-pair-enabled configuration (`818 SAT`, `154 MEMOUT`, `29 TIMEOUT` across all `1,001` unique instances), while the default StructHCP configuration reported in the thesis (with separation-pair reduction disabled) solves `826 / 1,001` instances with PAR-2 `649.4`s.

## CSV Schema (`benchmark_results.csv`)

| Column | Description |
| :--- | :--- |
| `graph_id` | 1-based FHCP Challenge Set graph ID (`1..1001`) |
| `status` | Outcome (`SAT`, `UNSAT`, `TIMEOUT`, `MEMOUT`, `ERROR`, `UNKNOWN`) |
| `solve_time_sec` | Solver runtime before independent verification (seconds) |
| `verify_time_sec` | `TourVerifier` runtime on the original graph (seconds) |
| `total_wall_sec` | Total wall-clock time measured by `runlim` (seconds) |
| `memory_mb` | Peak resident memory reported by `runlim` (MB) |
| `exit_code` | Process exit code |
| `timestamp` | UTC completion timestamp (ISO-8601) |

## Reproducing the Benchmark

From the repository root:

```bash
# Run full range (or split across two machines)
./scripts/run_benchmark.sh 1 1001 results/benchmark_full
./scripts/run_machine1.sh
./scripts/run_machine2.sh
```
