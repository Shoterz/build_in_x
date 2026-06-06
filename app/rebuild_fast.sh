#!/usr/bin/env bash
# Fast rebuild — Swift binary + Python scripts only.
# Skips Python deps (assumes site-packages already in place).
# Use when you edit .swift or .py files; NOT when you change Python dependencies.
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$APP_DIR/.." && pwd)"
APP_NAME="BuildInX"
BUILD_OUT="$APP_DIR/.build/release/$APP_NAME"
BUNDLE="$APP_DIR/.build/$APP_NAME.app"
RESOURCES="$BUNDLE/Contents/Resources"
MACOS="$BUNDLE/Contents/MacOS"

step() { printf "\n\033[1;34m==> %s\033[0m\n" "$*"; }
fail() { printf "\033[1;31mERROR: %s\033[0m\n" "$*" >&2; exit 1; }

[[ -d "$BUNDLE" ]] || fail ".app bundle missing. Run build_app.sh once first."

step "swift build -c release"
cd "$APP_DIR"
swift build -c release

[[ -f "$BUILD_OUT" ]] || fail "release binary not found at $BUILD_OUT"

step "replace binary in .app"
cp "$BUILD_OUT" "$MACOS/$APP_NAME"
chmod +x "$MACOS/$APP_NAME"

step "refresh Python scripts in .app"
SCRIPTS_DST="$RESOURCES/scripts"
for f in transcribe.py gen_captions.py post_video.py pipeline.py; do
    cp "$ROOT/$f" "$SCRIPTS_DST/$f"
done
rm -rf "$SCRIPTS_DST/voice" "$SCRIPTS_DST/presets"
cp -R "$ROOT/voice" "$SCRIPTS_DST/voice"
cp -R "$ROOT/presets" "$SCRIPTS_DST/presets"

# Ensure bundled real ffmpeg is in place (in case bundle was built before this fix).
BIN_DIR="$RESOURCES/bin"
FFMPEG_SRC="$APP_DIR/build_assets/ffmpeg"
if [[ -x "$FFMPEG_SRC" && ! -x "$BIN_DIR/ffmpeg" ]]; then
    mkdir -p "$BIN_DIR"
    cp "$FFMPEG_SRC" "$BIN_DIR/ffmpeg"
    chmod +x "$BIN_DIR/ffmpeg"
fi

printf "\n\033[1;32mFast rebuild done: %s\033[0m\n" "$BUNDLE"
printf "Launch: open '%s'\n" "$BUNDLE"
