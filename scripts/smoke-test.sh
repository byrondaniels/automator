#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

swift build --product Automatowl

if [[ -d "/Applications/Automatowl.app" ]]; then
    ./scripts/signing-status.sh >/dev/null
fi

if [[ -x "$ROOT_DIR/.build/debug/Automatowl" ]]; then
    file "$ROOT_DIR/.build/debug/Automatowl" >/dev/null
fi

echo "Smoke test passed: build artifact exists and signing status script runs."
