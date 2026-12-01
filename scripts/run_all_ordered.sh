#!/usr/bin/env bash
# ==============================================================================
# Script: scripts/run_all_ordered.sh
# Purpose: Single unattended fastest-first runner for all thesis Chapter 4 data.
#          Safe to interrupt and re-run anytime (resumes completed graphs).
# Usage:
#   ./scripts/run_all_ordered.sh [START_ID] [END_ID] [FLINDERS_DIR]
# Examples:
#   ./scripts/run_all_ordered.sh                      # Full 1..1001 on 1 VM
#   ./scripts/run_all_ordered.sh 1 500                # VM 1 (hub + 1..500)
#   ./scripts/run_all_ordered.sh 501 1001             # VM 2 (501..1001)
# ==============================================================================

set -euo pipefail

START_ID="${1:-1}"
END_ID="${2:-1001}"
FLINDERS_DIR="${3:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

mkdir -p results
LOG_FILE="results/master_run_${START_ID}_${END_ID}.log"

run_pipeline() {
    echo "=== [START $(date -u)] Range ${START_ID}..${END_ID} ==="

    if [ -n "$FLINDERS_DIR" ] && [ -d "$FLINDERS_DIR" ]; then
        echo "=== [Stage 1] Flinders 2,199 cubic census (~1 min) ==="
        ./scripts/run_flinders_cubic.sh "$FLINDERS_DIR" results/flinders_cubic
    fi

    if [ "$START_ID" -eq 1 ]; then
        echo "=== [Stage 2] Hub threshold sensitivity (38 unique runs, fastest-first) ==="
        ./scripts/run_hub_sensitivity.sh results/hub_sensitivity 200 300 400 500 600
    else
        echo "=== [Stage 2] Skipped hub sensitivity on shard START_ID=${START_ID} (runs on START_ID=1 VM) ==="
    fi

    echo "=== [Stage 3] Ablation 1/3: StructHCP default (${START_ID}..${END_ID}) ==="
    ./scripts/run_ablation_suite.sh default "$START_ID" "$END_ID" results/ablation

    echo "=== [Stage 4] Ablation 2/3: no_selection (${START_ID}..${END_ID}) ==="
    ./scripts/run_ablation_suite.sh no_selection "$START_ID" "$END_ID" results/ablation

    echo "=== [Stage 5] Ablation 3/3: original (${START_ID}..${END_ID}) ==="
    ./scripts/run_ablation_suite.sh original "$START_ID" "$END_ID" results/ablation

    echo "=== [Stage 6] Analyzing available CSVs -> results/analysis_summary/ ==="
    local ANALYZE_ARGS=(
        --default "results/ablation/default_*/benchmark_results.csv"
        --no-selection "results/ablation/no_selection_*/benchmark_results.csv"
        --original "results/ablation/original_*/benchmark_results.csv"
        --hub-dir results/hub_sensitivity
        --out-dir results/analysis_summary
    )
    if [ -f "results/flinders_cubic/flinders_cubic_results.csv" ]; then
        ANALYZE_ARGS+=(--flinders-csv results/flinders_cubic/flinders_cubic_results.csv)
    fi
    python3 scripts/analyze_thesis_results.py "${ANALYZE_ARGS[@]}"

    echo "=== [ALL DONE $(date -u)] ==="
}

run_pipeline 2>&1 | tee -a "$LOG_FILE"
