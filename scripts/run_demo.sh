#!/usr/bin/env bash
set -euo pipefail

if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
fi
if [ -d "$HOME/.cargo/bin" ]; then
    export PATH="$HOME/.cargo/bin:$PATH"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SOLVER_RUNNER="$SCRIPT_DIR/run_solver.sh"
OUT_DIR="$PROJECT_ROOT/demo_output"

mkdir -p "$OUT_DIR"

# Representative FHCP instances covering all 4 StructHCP routing branches:
#   1. graph343 : High-Degree Clusters (|V|=2021, |Q|=5)
#   2. graph74  : Paired Chains (|V|=462, >=15% deg-2 + BFS 2-coloring)
#   3. graph1   : Cubic Graphs (|V|=66, 3-regular directed CEGAR)
#   4. graph2   : General Default (|V|=70, undirected series contraction + CEGAR)
DEMO_IDS=(343 74 1 2)
DEMO_LABELS=(
    "High-Degree Clusters"
    "Paired Chains"
    "Cubic Graphs"
    "General Default"
)

echo "=============================================================================="
echo " StructHCP 4-Branch Live Demo (Independent TourVerifier Enabled)"
echo " Output directory: $OUT_DIR"
echo "=============================================================================="

PASSED=0
TOTAL=${#DEMO_IDS[@]}

for i in "${!DEMO_IDS[@]}"; do
    gid="${DEMO_IDS[$i]}"
    label="${DEMO_LABELS[$i]}"
    graph_file="$PROJECT_ROOT/FHCPCS-col/graph${gid}.col"
    tour_file="$OUT_DIR/graph${gid}.hcp"

    echo ""
    echo "--- [$((i + 1))/$TOTAL] graph${gid}.col ($label) ---"
    OUTPUT="$("$SOLVER_RUNNER" -i "$graph_file" -o "$tour_file" --timeout 30)"

    if ! echo "$OUTPUT" | grep -q "s SATISFIABLE"; then
        echo "[FAIL] graph${gid}.col did not return s SATISFIABLE"
        echo "$OUTPUT"
        exit 1
    fi

    SOLVE_T=$(echo "$OUTPUT" | awk -F': ' '/^solve_time_sec:/{print $2; exit}')
    VERIFY_T=$(echo "$OUTPUT" | awk -F': ' '/^verify_time_sec:/{print $2; exit}')
    echo "[PASS] s SATISFIABLE | solve: ${SOLVE_T:-?}s | verify: ${VERIFY_T:-?}s | tour: $tour_file"
    PASSED=$((PASSED + 1))
done

echo ""
echo "=============================================================================="
echo " Demo completed: $PASSED / $TOTAL branches verified SAT on original graphs."
echo "=============================================================================="
