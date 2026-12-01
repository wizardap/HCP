#!/usr/bin/env bash
# ==============================================================================
# Script: scripts/run_hub_sensitivity.sh
# Purpose: Evaluate hub-degree threshold sensitivity tau in {200,300,400,500,600}
#          with exact mathematical deduplication: instead of 450 naive runs, only
#          the unique (graph, Q(tau)) configurations differing from default
#          (tau=400) and non-triggered (no_selection) are executed (~38 runs),
#          ordered fastest-first by number of unique graphs per tau.
# Usage:
#   ./scripts/run_hub_sensitivity.sh [--plan-only] [OUTPUT_BASE_DIR] [TAU ...]
# ==============================================================================

set -euo pipefail

PLAN_ONLY=0
if [ "${1:-}" = "--plan-only" ]; then
    PLAN_ONLY=1
    shift 1
fi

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
MAP_FILE="$OUT_BASE/hub_sensitivity_map.json"
RUN_PLAN_FILE="$OUT_BASE/run_plan_ordered.txt"

python3 - "$FHCP_DIR" "$OUT_BASE" "$MAP_FILE" "$RUN_PLAN_FILE" "${TAUS[@]}" <<'PY'
import glob, json, os, sys
from collections import Counter, defaultdict

fhcp_dir, out_base, map_file, run_plan_file = sys.argv[1:5]
taus = [int(x) for x in sys.argv[5:]]
scan_taus = sorted(set(taus) | {400})

per_graph = {}
union_gids = []

for path in sorted(glob.glob(os.path.join(fhcp_dir, "graph*.col"))):
    deg = Counter()
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if line.startswith("e "):
                parts = line.split()
                if len(parts) >= 3:
                    deg[int(parts[1])] += 1
                    deg[int(parts[2])] += 1
    gid = int(os.path.basename(path).replace("graph", "").replace(".col", ""))
    q_by_tau = {}
    any_hit = False
    for t in scan_taus:
        q = tuple(sorted(u for u, d in deg.items() if d >= t))
        if len(q) in (5, 10):
            q_by_tau[t] = q
            if t in taus:
                any_hit = True
        else:
            q_by_tau[t] = None
    if any_hit:
        per_graph[gid] = q_by_tau
        union_gids.append(gid)

mapping = {}
unique_runs_by_tau = defaultdict(list)
nosel_dups = 0
default_dups = 0

for gid in union_gids:
    m = per_graph[gid]
    q400 = m.get(400)
    canonical_for_q = {}
    g_map = {}
    # Assign canonical run_tau descending so shared pairs (e.g. tau 200 & 300) run once
    for t in sorted(taus, reverse=True):
        qt = m[t]
        if qt is None:
            nosel_dups += 1
            g_map[str(t)] = {"source": "no_selection"}
        elif qt == q400:
            default_dups += 1
            g_map[str(t)] = {"source": "default"}
        else:
            if qt not in canonical_for_q:
                canonical_for_q[qt] = t
                unique_runs_by_tau[t].append(gid)
            g_map[str(t)] = {"source": "unique", "run_tau": canonical_for_q[qt]}
    mapping[str(gid)] = g_map

ordered_taus = sorted(unique_runs_by_tau.keys(), key=lambda t: (len(unique_runs_by_tau[t]), -t))

with open(run_plan_file, "w", encoding="utf-8") as rpf:
    for t in ordered_taus:
        gids_t = sorted(unique_runs_by_tau[t])
        id_file = os.path.join(out_base, f"ids_tau_{t}.txt")
        with open(id_file, "w", encoding="utf-8") as idf:
            for gid in gids_t:
                idf.write(f"{gid}\n")
        rpf.write(f"{t} {len(gids_t)} {id_file}\n")

payload = {
    "taus": taus,
    "union_gids": union_gids,
    "unique_runs_by_tau": {str(t): sorted(unique_runs_by_tau[t]) for t in ordered_taus},
    "mapping": mapping,
}
with open(map_file, "w", encoding="utf-8") as mf:
    json.dump(payload, mf, indent=2)

naive_total = len(union_gids) * len(taus)
unique_total = sum(len(v) for v in unique_runs_by_tau.values())
print(f"[HUB_SENSITIVITY] Union size: {len(union_gids)} graphs across taus={taus} (naive runs: {naive_total})")
print(f"  - Reused from no_selection (not triggered): {nosel_dups}")
print(f"  - Reused from default tau=400 (identical Q): {default_dups}")
print(f"  - Genuinely unique runs to execute (fastest-first): {unique_total}")
for t in ordered_taus:
    print(f"    * tau={t}: {len(unique_runs_by_tau[t])} unique graph(s)")
PY

if [ "$PLAN_ONLY" -eq 1 ]; then
    echo "[HUB_SENSITIVITY] --plan-only active, skipping solver execution."
    exit 0
fi

export RAYON_NUM_THREADS="${RAYON_NUM_THREADS:-3}"
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-3}"
export TIMEOUT_SEC="${TIMEOUT_SEC:-1800}"
export MEM_LIMIT_MB="${MEM_LIMIT_MB:-7168}"

while read -r tau count id_file; do
    [ -z "${tau:-}" ] && continue
    echo "=============================================================================="
    echo "[HUB_SENSITIVITY] Running tau=${tau} (${count} unique graph(s), fastest-first)..."
    GRAPH_ID_LIST_FILE="$id_file" "$SCRIPT_DIR/run_benchmark.sh" 1 1001 "$OUT_BASE/tau_${tau}" --hub-min-degree "$tau"
done < "$RUN_PLAN_FILE"
