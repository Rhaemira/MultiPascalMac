#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BINARY="${1:-$ROOT/.build/release/mpwin}"
ROUNDS="${2:-7}"
python3 "$ROOT/Scripts/benchmark.py" "$BINARY" --rounds "$ROUNDS"
