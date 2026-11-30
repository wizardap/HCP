#!/usr/bin/env bash
# ==============================================================================
# Script: scripts/run_ablation_suite.sh
# Purpose: Run any of the 4 StructHCP ablation configurations on c4-highcpu-8
# Usage:
#   ./scripts/run_ablation_suite.sh <default|no_selection|original|sep_pairs|all> [START_ID] [END_ID] [OUTPUT_BASE_DIR]
# Examples:
#   # VM 1 (graphs 1..500) & VM 2 (graphs 501..1001) for default StructHCP:
#   ./scripts/run_ablation_suite.sh default 1 500 results/ablation
#   ./scripts/run_ablation_suite.sh default 501 1001 results/ablation
# ==============================================================================

set -euo pipefail

CONFIG="${1:-}"
START_ID="${2:-1}"
END_ID="${3:-1001}"
OUT_BASE="${4:-results/ablation}"

if [ -z "$CONFIG" ]; then
    echo "Usage: $0 <default|no_selection|original|sep_pairs|all> [START_ID] [END_ID] [OUTPUT_BASE_DIR]"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="$SCRIPT_DIR/run_benchmark.sh"

export RAYON_NUM_THREADS="${RAYON_NUM_THREADS:-3}"
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-3}"
export TIMEOUT_SEC="${TIMEOUT_SEC:-1800}"
export MEM_LIMIT_MB="${MEM_LIMIT_MB:-7168}"

run_one() {
    local name="$1"
    shift
    local out_dir="$OUT_BASE/${name}_${START_ID}_${END_ID}"
    echo "[ABLATION] Running configuration '$name' on graphs ${START_ID}..${END_ID} -> $out_dir"
    "$RUNNER" "$START_ID" "$END_ID" "$out_dir" "$@"
}

case "$CONFIG" in
    default)
        run_one "default"
        ;;
    no_selection)
        run_one "no_selection" --no-selection
        ;;
    original)
        run_one "original" --no-selection --no-contract
        ;;
    sep_pairs)
        run_one "sep_pairs" --enable-sep-pairs
        ;;
    all)
        run_one "default"
        run_one "no_selection" --no-selection
        run_one "original" --no-selection --no-contract
        ;;
    *)
        echo "[ERROR] Unknown configuration: '$CONFIG'"
        echo "Valid options: default, no_selection, original, sep_pairs, all"
        exit 1
        ;;
esac
