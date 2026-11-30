#!/usr/bin/env bash
# ==============================================================================
# Script: scripts/run_flinders_cubic.sh
# Purpose: Run StructHCP (pure 3-regular mode, 5s limit, 7168MB) over the
#          2,199 labeled Flinders cubic graphs (|V| in {10,12,14,16,18}) and
#          compute per-|V| counts + t_50 / t_max for Thesis Table 4.5.
# Usage:
#   ./scripts/run_flinders_cubic.sh <FLINDERS_DIR> [OUTPUT_DIR]
# ==============================================================================

set -euo pipefail

if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
fi

FLINDERS_DIR="${1:-}"
OUT_DIR="${2:-results/flinders_cubic}"

if [ -z "$FLINDERS_DIR" ] || [ ! -d "$FLINDERS_DIR" ]; then
    echo "Usage: $0 <FLINDERS_DIR> [OUTPUT_DIR]"
    echo "Expects a directory containing the 2,199 Flinders labeled cubic graphs (.col or .hcp) for |V| in {10, 12, 14, 16, 18}."
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SOLVER_BIN="$PROJECT_ROOT/target/release/structhcp"

if command -v cargo >/dev/null 2>&1; then
    (cd "$PROJECT_ROOT" && cargo build --release)
fi
if [ ! -x "$SOLVER_BIN" ]; then
    echo "[ERROR] Missing solver binary: $SOLVER_BIN"
    exit 1
fi

export RAYON_NUM_THREADS=1
export OMP_NUM_THREADS=1
mkdir -p "$OUT_DIR/logs"

CSV_FILE="$OUT_DIR/flinders_cubic_results.csv"

python3 - "$FLINDERS_DIR" "$SOLVER_BIN" "$OUT_DIR" "$CSV_FILE" <<'PY'
import csv, os, re, statistics, subprocess, sys, time
from collections import defaultdict

flinders_dir, solver_bin, out_dir, csv_path = sys.argv[1:5]
files = []
for root, _, names in os.walk(flinders_dir):
    for name in sorted(names):
        if name.endswith((".col", ".hcp", ".tsp")):
            files.append(os.path.join(root, name))

if not files:
    print(f"[ERROR] No .col/.hcp/.tsp files found under {flinders_dir}", file=sys.stderr)
    sys.exit(1)

def count_vertices(path):
    nodes = set()
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            s = line.strip()
            if not s or s.startswith(("c ", "COMMENT", "NAME", "TYPE", "EDGE_DATA_FORMAT", "EOF")):
                continue
            if s.startswith("p "):
                parts = s.split()
                if len(parts) >= 3 and parts[2].isdigit():
                    return int(parts[2])
            if s.startswith("DIMENSION"):
                m = re.search(r"(\d+)", s)
                if m:
                    return int(m.group(1))
            if s.startswith("e "):
                parts = s.split()
                if len(parts) >= 3:
                    nodes.add(parts[1]); nodes.add(parts[2])
            elif re.match(r"^\d+\s+\d+$", s):
                a, b = s.split()
                nodes.add(a); nodes.add(b)
    return len(nodes)

print(f"[FLINDERS] Found {len(files)} graph files. Running solver (5s limit)...")
rows = []
for idx, path in enumerate(files, 1):
    n_verts = count_vertices(path)
    t0 = time.perf_counter()
    proc = subprocess.run(
        [solver_bin, "-i", path, "--timeout", "5", "--cubic-max-deg", "3"],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    wall = time.perf_counter() - t0
    out = proc.stdout + "\n" + proc.stderr
    m_time = re.search(r"solve_time_sec:\s*([0-9.]+)", out)
    elapsed = float(m_time.group(1)) if m_time else wall

    if "s SATISFIABLE" in out:
        status = "SAT"
        unsat_stage = ""
    elif "s UNSATISFIABLE" in out:
        status = "UNSAT"
        if "cut-vertex" in out or "Cut-vertex" in out or "Infeasible" in out:
            unsat_stage = "cut_vertex"
        else:
            unsat_stage = "biconnected_cegar"
    else:
        status = "UNKNOWN"
        unsat_stage = ""

    rows.append({
        "file": os.path.relpath(path, flinders_dir),
        "vertices": n_verts,
        "status": status,
        "unsat_stage": unsat_stage,
        "time_sec": f"{elapsed:.6f}",
    })
    if idx % 200 == 0 or idx == len(files):
        print(f"  processed {idx}/{len(files)}")

with open(csv_path, "w", newline="", encoding="utf-8") as fh:
    writer = csv.DictWriter(fh, fieldnames=["file", "vertices", "status", "unsat_stage", "time_sec"])
    writer.writeheader()
    writer.writerows(rows)

print(f"[FLINDERS] Wrote results CSV to {csv_path}\n")
by_v = defaultdict(list)
for r in rows:
    by_v[int(r["vertices"])].append(r)

print("|V| | Non-Ham | Cut-vertex UNSAT | Biconnected UNSAT | Ham SAT | t_50 (s) | t_max (s)")
print("--- | ------- | ---------------- | ----------------- | ------- | -------- | ---------")
for v in sorted(by_v):
    grp = by_v[v]
    cut_u = sum(1 for r in grp if r["status"] == "UNSAT" and r["unsat_stage"] == "cut_vertex")
    bic_u = sum(1 for r in grp if r["status"] == "UNSAT" and r["unsat_stage"] == "biconnected_cegar")
    sat_c = sum(1 for r in grp if r["status"] == "SAT")
    ts = [float(r["time_sec"]) for r in grp]
    print(f"{v:3d} | {cut_u + bic_u:7d} | {cut_u:16d} | {bic_u:17d} | {sat_c:7d} | {statistics.median(ts):8.4f} | {max(ts):9.4f}")
PY
