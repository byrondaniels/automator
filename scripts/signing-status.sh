#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:-/Applications/Automatowl.app}"

if [[ ! -d "$APP_PATH" ]]; then
    echo "App not found: $APP_PATH"
    exit 1
fi

echo "Bundle: $APP_PATH"
echo
/usr/bin/codesign -dv "$APP_PATH" 2>&1 || true
echo
echo "Tip: build with SIGN_IDENTITY=\"Apple Development: Your Name (...)\" scripts/build-app.sh for a more stable permission identity."
