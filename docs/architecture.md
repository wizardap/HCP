# StructHCP Solver Architecture (`src/cegar-fix`)

This document describes the active Rust implementation of **StructHCP** in [`src/cegar-fix/`](../src/cegar-fix/).

## 1. Module Organization (`src/cegar-fix/src/`)

- **`main.rs` / `lib.rs`**: CLI entry point and public library exports. Maps solver results to standard DIMACS-like output lines (`s SATISFIABLE`, `s UNSATISFIABLE` on `UNSAT`/`Infeasible`/`cut-vertex` errors, and `s UNKNOWN` otherwise).
- **`core/`**:
  - `graph.rs`: Undirected graph representation (`Graph`) with 1-based `i32` vertex IDs (`adjacency_list` and deterministic `adjacency_list_btree`).
  - `file_operations.rs`: DIMACS `.col` parser (`parse_graph_from_file`, parsing `e u v` edge lines).
  - `solver_utils.rs`: `create_solver_with_deadline(deadline)`, attaching a CaDiCaL terminator callback so C++ FFI calls honor per-instance wall-clock deadlines.
  - `tour_verifier.rs`: Independent `TourVerifier::verify(raw_g, tour)` checking exact length $|V|$, vertex bijection, and edge membership in $G$, plus TSPLIB `.hcp` export (`write_tsplib_hcp`).
- **`decomp/`**:
  - `fast_filters.rs`: Linear-time necessary conditions (`check_fast_invariants`): connectivity, $\delta(G) \ge 2$, biconnectivity (no articulation point / 1-cut), and bipartite parity balance.
  - `hub_cluster.rs`: Branch 1 (*High-Degree Clusters*) — detects hub set $Q = \{v : \deg(v) \ge 400\}$ with $|Q| \in \{5, 10\}$, decomposes $G \setminus R$ into blocks $K_h$, solves boundary pairings $p_{ab}^h$, and composes a global tour.
  - `alternating_pairs.rs`: Branch 2 (*Paired Chains*) — detects graphs with $\ge 15\%$ degree-2 vertices and valid BFS 2-coloring into directed source/sink pairs $(s_i, t_i)$.
  - `spqr_series.rs`: Maximal degree-2 chain contraction producing reduced graph $H$, forced virtual edges $F$, and reversible mapping $\rho$ (`contract_series_chains`, `expand_series_tour`).
  - `spqr_parallel.rs`: Optional 2-cut separation-pair detection and subcomponent extraction (`find_separation_pairs`, `extract_subcomponent_graph`).
- **`solver/`**:
  - `directed_cegar.rs`: Branch 3 (*Cubic Graphs*) — complete directed-arc CEGAR ($y_{uv}, y_{vu}$) for 3-regular / near-cubic graphs without auxiliary degree-cardinality variables, plus directed $s$--$t$ path solving for 2-cut subcomponents.
  - `cegar_engine.rs`: Branch 4 (*General Default*) — incremental undirected SAT--CEGAR on $(H, F)$ with Sinz sequential-counter cardinality encoding, restricted 2-opt/3-opt subcycle merging preserving forced edges $F$, and dummy-vertex $s$--$t$ spanning-path solving.
- **`assembly/`**:
  - `tour_stitcher.rs`: Splices solved 2-cut subpaths across virtual edges $(u, v)$ (`stitch_subpath`).
- **`pipeline/`**:
  - `options.rs`: CLI flag parser (`Options`), honoring `-i/--input`, `-o/--output-tour`, `-t/--timeout`, `--batch`, `--workers`, and `--checkpoint`.
  - `solver_pipeline.rs`: End-to-end orchestration (`solve_single_graph`, `run_batch`, `verify_and_export`, `find_graph_file`).

## 2. Execution Flow & Architectural Invariants

```text
Input Graph G = (V, E)
  │
  ▼
[decomp/fast_filters.rs]  Linear checks: connected, min_deg >= 2, biconnected, bipartite parity
  │  (Fail -> s UNSATISFIABLE)
  ▼
[pipeline/solver_pipeline.rs]  Priority structural routing (with fallback to General Default):
  ├── 1. hub_cluster       (Q = {deg >= 400}, |Q| in {5, 10})
  ├── 2. alternating_pairs (>= 15% deg-2 + BFS 2-coloring)
  ├── 3. directed_cegar    (cubic / near-cubic graphs)
  └── 4. spqr_series -> (H, F, rho) -> [optional spqr_parallel] -> cegar_engine -> tour_stitcher
  │
  ▼
[core/tour_verifier.rs]  Independent TourVerifier::verify(&raw_g, &tour)
  │  (Only after passing verification)
  ▼
s SATISFIABLE (+ optional TSPLIB .hcp export)
```

Key invariants enforced across the codebase:
1. **Zero graph-ID routing or precomputed caches:** Decisions depend purely on graph topology.
2. **Independent verification before reporting `SAT`:** Every branch routes its candidate vertex sequence through `verify_and_export` -> `TourVerifier::verify` on the original uncontracted graph $G$.
3. **Deterministic deadline enforcement:** Every CaDiCaL solver instance is created via `create_solver_with_deadline`.

## 3. Rust Test Suite

Run unit and fast integration tests from the repository root (`HCP/`):

```bash
cargo test --release --manifest-path src/cegar-fix/Cargo.toml --lib
cargo test --release --manifest-path src/cegar-fix/Cargo.toml \
  --test test_fast_filters \
  --test test_spqr_series \
  --test test_spqr_parallel \
  --test test_tour_stitcher \
  --test test_tour_verifier \
  --test test_cegar_engine \
  --test test_block_solver \
  --test test_principled_invariance \
  --test test_principled_pipeline \
  --test test_directed_cubic \
  --test test_unified_cli_batch
```

> **Note:** Do not run a bare `cargo test` for quick checks because `tests/test_11_challenge_regression.rs` invokes full 1,800-second challenge runs on large graphs (`710..990`).
