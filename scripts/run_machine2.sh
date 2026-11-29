#!/usr/bin/env bash
# ==============================================================================
# Script: scripts/run_machine2.sh
# Purpose: Execute Benchmark Suite on Machine 2 (Default: Graphs 701 to 1001)
# Usage:
#   ./scripts/run_machine2.sh                    # Runs default: 701 to 1001
#   ./scripts/run_machine2.sh <START> <END> [DIR]# Custom range/testing
# ==============================================================================

set -euo pipefail

# Ensure Cargo/Rust environment is sourced if present
if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
fi
if [ -d "$HOME/.cargo/bin" ]; then
    export PATH="$HOME/.cargo/bin:$PATH"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Default: 701 to 1001 into results/benchmark_machine2
START_ID="${1:-701}"
END_ID="${2:-1001}"
OUTPUT_DIR="${3:-results/benchmark_machine2}"

echo "[MACHINE 2] Initializing benchmark for Graphs $START_ID to $END_ID..."
echo "[MACHINE 2] Output directory: $OUTPUT_DIR"

exec "$SCRIPT_DIR/run_benchmark.sh" "$START_ID" "$END_ID" "$OUTPUT_DIR"
