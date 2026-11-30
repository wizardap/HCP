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
MANIFEST="$PROJECT_ROOT/src/structhcp/Cargo.toml"
BINARY="$PROJECT_ROOT/src/structhcp/target/release/structhcp"

if [ ! -x "$BINARY" ]; then
    echo "[*] Release binary not found. Building structhcp..."
    cargo build --manifest-path "$MANIFEST" --release
fi

exec "$BINARY" "$@"
