#!/usr/bin/env bash
# Package BuildInX.app into a distributable DMG.
# Requires: bash build_app.sh to have run first (produces .build/BuildInX.app).
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="$APP_DIR/.build/BuildInX.app"
DMG_OUT="$APP_DIR/.build/BuildInX.dmg"

[[ -d "$APP_BUNDLE" ]] || { echo "ERROR: $APP_BUNDLE missing. Run build_app.sh first." >&2; exit 1; }
command -v create-dmg >/dev/null || { echo "ERROR: create-dmg not in PATH (brew install create-dmg)." >&2; exit 1; }

rm -f "$DMG_OUT"

# Stage so create-dmg only sees the .app
STAGE="$APP_DIR/.build/dmg_stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP_BUNDLE" "$STAGE/"

create-dmg \
    --volname "Build in X" \
    --window-pos 200 120 \
    --window-size 600 380 \
    --icon-size 100 \
    --icon "BuildInX.app" 150 200 \
    --hide-extension "BuildInX.app" \
    --app-drop-link 450 200 \
    --no-internet-enable \
    "$DMG_OUT" \
    "$STAGE/" || {
        # create-dmg sometimes returns non-zero on cosmetic warnings; check for output
        [[ -f "$DMG_OUT" ]] || { echo "DMG creation failed."; exit 1; }
        echo "create-dmg warned but produced DMG."
    }

rm -rf "$STAGE"

du -sh "$DMG_OUT"
echo "Done: $DMG_OUT"
