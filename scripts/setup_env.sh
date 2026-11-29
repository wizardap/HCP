#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
MANIFEST="$PROJECT_ROOT/src/cegar-fix/Cargo.toml"
BINARY="$PROJECT_ROOT/src/cegar-fix/target/release/cegar-fix"

echo "================================================================="
echo " StructHCP Solver Environment Setup (Rust / CaDiCaL)"
echo "================================================================="

INSTALL_DEPS=0
if [ "${1:-}" = "--install-deps" ]; then
    INSTALL_DEPS=1
fi

# Step 1: System C/C++ build dependencies (required by rustsat-cadical)
if [ "$INSTALL_DEPS" -eq 1 ] || ! command -v gcc >/dev/null 2>&1 || ! command -v g++ >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        echo "[*] Installing system C/C++ build dependencies..."
        sudo apt-get update -y
        sudo apt-get install -y \
            build-essential \
            gcc \
            g++ \
            make \
            cmake \
            pkg-config \
            zlib1g-dev \
            curl \
            git
    else
        echo "[!] gcc/g++ missing and apt-get unavailable. Please install a C/C++ toolchain manually."
        exit 1
    fi
else
    echo "[*] C/C++ toolchain detected: $(gcc --version | head -n 1)"
fi

# Step 2: Rust toolchain
if [ -f "$HOME/.cargo/env" ]; then
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
fi
if [ -d "$HOME/.cargo/bin" ]; then
    export PATH="$HOME/.cargo/bin:$PATH"
fi

if ! command -v cargo >/dev/null 2>&1; then
    echo "[*] Installing Rust via rustup..."
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
else
    echo "[*] Rust detected: $(rustc --version)"
fi

# Step 3: Build release binary
echo "[*] Building cegar-fix in release mode..."
cargo build --release --manifest-path "$MANIFEST"
echo "[*] Release binary ready: $BINARY"

# Step 4: Quick smoke test
echo "[*] Running smoke test on FHCPCS-col/graph1.col..."
SMOKE_OUT="$("$BINARY" -i "$PROJECT_ROOT/FHCPCS-col/graph1.col" --timeout 15)"
echo "$SMOKE_OUT" | grep -q "s SATISFIABLE"
echo "[*] Smoke test passed (FHCPCS-col/graph1.col -> s SATISFIABLE)."
echo "================================================================="
echo " Setup complete!"
echo "================================================================="
