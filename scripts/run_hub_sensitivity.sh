#!/usr/bin/env bash
# ==============================================================================
# Script: scripts/run_hub_sensitivity.sh
# Purpose: Evaluate hub-degree threshold sensitivity tau in {200,300,400,500,600}
#          on the exact union of FHCP graphs where |Q(tau)| in {5, 10}.
# Usage:
#   ./scripts/run_hub_sensitivity.sh [OUTPUT_BASE_DIR] [TAU ...]
# ==============================================================================

set -euo pipefail

OUT_BASE="${1:-results/hub_sensitivity}"
if [ "$#" -ge 1 ]; then
    shift 1
fi
if [ "$#" -gt 0 ]; then
    TAUS=("$@")
else
    TAUS=(200 300 400 500 600)
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
FHCP_DIR="$PROJECT_ROOT/FHCPCS-col"
mkdir -p "$OUT_BASE"
ID_LIST_FILE="$OUT_BASE/hub_union_ids.txt"

python3 - "$FHCP_DIR" "$ID_LIST_FILE" "${TAUS[@]}" <<'PY'
import glob, os, sys
from collections import Counter

fhcp_dir = sys.argv[1]
out_path = sys.argv[2]
taus = [int(x) for x in sys.argv[3:]]
union_ids = set()

for path in sorted(glob.glob(os.path.join(fhcp_dir, "graph*.col"))):
    deg = Counter()
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if line.startswith("e "):
                parts = line.split()
                if len(parts) >= 3:
                    deg[parts[1]] += 1
                    deg[parts[2]] += 1
    degs = list(deg.values())
    gid = int(os.path.basename(path).replace("graph", "").replace(".col", ""))
    for tau in taus:
        cnt = sum(1 for d in degs if d >= tau)
        if cnt in (5, 10):
            union_ids.add(gid)

sorted_ids = sorted(union_ids)
with open(out_path, "w", encoding="utf-8") as out:
    for gid in sorted_ids:
        out.write(f"{gid}\n")
print(f"[HUB_SENSITIVITY] Wrote {len(sorted_ids)} candidate graph IDs across taus={taus} to {out_path}")
PY

export RAYON_NUM_THREADS="${RAYON_NUM_THREADS:-3}"
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-3}"
export TIMEOUT_SEC="${TIMEOUT_SEC:-1800}"
export MEM_LIMIT_MB="${MEM_LIMIT_MB:-7168}"
export GRAPH_ID_LIST_FILE="$ID_LIST_FILE"

for tau in "${TAUS[@]}"; do
    echo "=============================================================================="
    echo "[HUB_SENSITIVITY] Running tau=${tau}..."
    "$SCRIPT_DIR/run_benchmark.sh" 1 1001 "$OUT_BASE/tau_${tau}" --hub-min-degree "$tau"
done
