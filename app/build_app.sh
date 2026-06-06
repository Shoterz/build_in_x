#!/usr/bin/env bash
# Build the BuildInX.app bundle with everything required at runtime:
#   - SwiftUI binary
#   - Portable Python (python-build-standalone)
#   - Site-packages with playwright + mlx-whisper
#   - Bundled Chromium (Playwright browser)
#   - Python scripts (transcribe.py, gen_captions.py, post_video.py)
#   - voice/ and presets/ MD files
#
# Re-runnable. Cleans up old build first.

set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$APP_DIR/.." && pwd)"
APP_NAME="BuildInX"
BUILD_OUT="$APP_DIR/.build/release/$APP_NAME"
BUNDLE="$APP_DIR/.build/$APP_NAME.app"
RESOURCES="$BUNDLE/Contents/Resources"
MACOS="$BUNDLE/Contents/MacOS"
PYTHON_TAR="$APP_DIR/build_assets/python.tar.gz"
PORTABLE_PY_DIR="$APP_DIR/build_assets/python"

step() { printf "\n\033[1;34m==> %s\033[0m\n" "$*"; }
fail() { printf "\033[1;31mERROR: %s\033[0m\n" "$*" >&2; exit 1; }

step "1/7 swift build (release)"
cd "$APP_DIR"
swift build -c release

[[ -f "$BUILD_OUT" ]] || fail "release binary not found at $BUILD_OUT"

step "2/7 reset app bundle"
rm -rf "$BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

step "3/7 copy executable"
cp "$BUILD_OUT" "$MACOS/$APP_NAME"
chmod +x "$MACOS/$APP_NAME"

step "4/7 write Info.plist"
cat > "$BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>com.zaylenyung.buildinx</string>
    <key>CFBundleName</key><string>Build in X</string>
    <key>CFBundleDisplayName</key><string>Build in X</string>
    <key>CFBundleVersion</key><string>0.1.0</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

step "5/7 unpack bundled Python"
[[ -f "$PYTHON_TAR" ]] || fail "portable Python tar not found at $PYTHON_TAR. Run download step first."
rm -rf "$PORTABLE_PY_DIR"
mkdir -p "$PORTABLE_PY_DIR"
tar -xzf "$PYTHON_TAR" -C "$PORTABLE_PY_DIR"
[[ -x "$PORTABLE_PY_DIR/python/bin/python3" ]] || fail "extracted python missing"
cp -R "$PORTABLE_PY_DIR/python" "$RESOURCES/python"

PY="$RESOURCES/python/bin/python3"
SITE_PACKAGES="$RESOURCES/site-packages"
mkdir -p "$SITE_PACKAGES"

step "6/7 install Python deps into bundled site-packages"
"$PY" -m pip install --upgrade pip
"$PY" -m pip install --target "$SITE_PACKAGES" --upgrade playwright mlx-whisper

# Install Chromium for playwright
PLAYWRIGHT_BROWSERS_PATH="$RESOURCES/playwright-browsers" \
PYTHONPATH="$SITE_PACKAGES" \
"$PY" -m playwright install chromium

# Copy bundled arm64 ffmpeg (real full build, not Playwright's stripped one) into Resources/bin.
# Playwright's ffmpeg is webm+VP8 only and cannot decode iPhone H.264/AAC clips.
BIN_DIR="$RESOURCES/bin"
mkdir -p "$BIN_DIR"
FFMPEG_SRC="$APP_DIR/build_assets/ffmpeg"
[[ -x "$FFMPEG_SRC" ]] || fail "Bundled ffmpeg missing at $FFMPEG_SRC. Download an arm64 build first."
cp "$FFMPEG_SRC" "$BIN_DIR/ffmpeg"
chmod +x "$BIN_DIR/ffmpeg"

# Pre-warm the whisper base.en model so first run is fast for users
PYTHONPATH="$SITE_PACKAGES" \
HF_HOME="$RESOURCES/huggingface_cache" \
"$PY" - <<'PYEOF' || echo "(model prewarm best-effort, continuing)"
try:
    from huggingface_hub import snapshot_download
    snapshot_download(repo_id="mlx-community/whisper-base.en-mlx")
    print("Whisper base.en cached.")
except Exception as e:
    print("Skipped prewarm:", e)
PYEOF

step "7/7 copy app scripts + voice/preset assets"
SCRIPTS_DST="$RESOURCES/scripts"
mkdir -p "$SCRIPTS_DST"
for f in transcribe.py gen_captions.py post_video.py pipeline.py; do
    cp "$ROOT/$f" "$SCRIPTS_DST/$f"
done
cp -R "$ROOT/voice" "$SCRIPTS_DST/voice"
cp -R "$ROOT/presets" "$SCRIPTS_DST/presets"

du -sh "$BUNDLE" || true
printf "\n\033[1;32mDone: %s\033[0m\n" "$BUNDLE"
printf "Run: open '%s'\n" "$BUNDLE"
