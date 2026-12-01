#!/usr/bin/env bash
set -euo pipefail

# Builds a self-contained macOS .app bundle (dist/BabelFloat.app) with:
# - Native OPPO-style floating subtitle overlay + ScreenCaptureKit system audio + mic picker
# - Compiled Rust libbabel_bridge.dylib (SenseVoice ONNX + Qwen2.5-1.5B Metal)
# - All local models bundled directly inside BabelFloat.app/Contents/Resources/models/
# Works with Apple CommandLineTools alone (no full Xcode required)!

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/dist/BabelFloat.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
FRAMEWORKS="$CONTENTS/Frameworks"
RESOURCES="$CONTENTS/Resources"

# Sync version & build number from app/pubspec.yaml (overridable via env vars)
PUBSPEC_VER="$(awk '/^version:/ {print $2; exit}' "$ROOT/app/pubspec.yaml" 2>/dev/null || echo "0.2.0+2")"
APP_VERSION="${BABELFLOAT_VERSION:-${PUBSPEC_VER%%+*}}"
APP_VERSION="${APP_VERSION#v}"
APP_BUILD="${BABELFLOAT_BUILD:-${PUBSPEC_VER##*+}}"
if [[ "$APP_BUILD" == "$PUBSPEC_VER" || -z "$APP_BUILD" ]]; then
  APP_BUILD="1"
fi
ARCH_TAG="arm64"
echo "Building BabelFloat macOS v${APP_VERSION} (build ${APP_BUILD}, ${ARCH_TAG})"

echo "=== 1. Compiling native macOS SwiftUI/AppKit binary ==="
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$FRAMEWORKS" "$RESOURCES/models"

swiftc -O \
  -target arm64-apple-macos13.0 \
  -framework AppKit \
  -framework SwiftUI \
  -framework Metal \
  -framework ScreenCaptureKit \
  -framework AVFoundation \
  -framework CoreMedia \
  "$ROOT/macos-app/BabelFloatMac.swift" \
  -o "$MACOS_DIR/BabelFloat"

echo "=== 2. Bundling Rust native engine & sherpa-onnx/whisper/llama dynamic libs ==="
cp "$ROOT/rust/target/release/libbabel_bridge.dylib" "$FRAMEWORKS/"
if [[ -f "$ROOT/rust/target/release/libbabel_whisper.dylib" ]]; then
  cp "$ROOT/rust/target/release/libbabel_whisper.dylib" "$FRAMEWORKS/"
  install_name_tool -add_rpath "@loader_path" "$FRAMEWORKS/libbabel_whisper.dylib" 2>/dev/null || true
fi
# Copy companion sherpa-onnx & onnxruntime dylibs from target/release/deps
for lib in "$ROOT"/rust/target/release/deps/libonnxruntime.1.*.dylib "$ROOT"/rust/target/release/deps/libsherpa-onnx*.dylib; do
  if [[ -f "$lib" ]]; then
    cp -f "$lib" "$FRAMEWORKS/"
  fi
done
# Symlink libonnxruntime.dylib -> versioned dylib to avoid 50MB duplication
if [[ -f "$FRAMEWORKS/libonnxruntime.1.17.1.dylib" ]]; then
  ln -sf "libonnxruntime.1.17.1.dylib" "$FRAMEWORKS/libonnxruntime.dylib"
fi

install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/BabelFloat" 2>/dev/null || true
install_name_tool -add_rpath "@loader_path" "$FRAMEWORKS/libbabel_bridge.dylib" 2>/dev/null || true
if [[ -f "$FRAMEWORKS/libsherpa-onnx-c-api.dylib" ]]; then
  install_name_tool -add_rpath "@loader_path" "$FRAMEWORKS/libsherpa-onnx-c-api.dylib" 2>/dev/null || true
fi

echo "=== 3. Bundling local models (if present) & AppIcon into .app Resources ==="
if [[ -d "$ROOT/models" ]]; then
  rsync -a --delete "$ROOT/models/" "$RESOURCES/models/"
else
  echo "Skipping local models bundle (lightweight build — download on demand via scripts/fetch_models.py)"
fi
if [[ -f "$ROOT/assets/AppIcon.icns" ]]; then
  cp "$ROOT/assets/AppIcon.icns" "$RESOURCES/AppIcon.icns"
fi

echo "=== 4. Writing Info.plist & codesigning ==="
cat > "$CONTENTS/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>BabelFloat</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.babelfloat.mac</string>
  <key>CFBundleName</key>
  <string>BabelFloat</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${APP_BUILD}</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>BabelFloat 需要访问麦克风以进行本地实时语音识别、翻译和录音。</string>
  <key>NSScreenCaptureUsageDescription</key>
  <string>BabelFloat 需要“屏幕与系统音频录制”权限以采集系统声音生成实时字幕（纯本地处理）。</string>
</dict>
</plist>
EOF

# Sign in /tmp to avoid iCloud Drive FileProvider xattr detritus inside ~/Documents.
# Matches xiecheesejohn/copym's signing pattern:
#   1) Use MACOS_SIGN_IDENTITY env var if set (CI / GitHub Actions)
#   2) Otherwise auto-detect local "BabelFloat Code Signing" cert SHA-1 in login keychain
#   3) Fall back to ad-hoc signature (-) if no certificate is installed
SIGN_IDENTITY="${MACOS_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
  SIGN_IDENTITY="$(security find-certificate -c "BabelFloat Code Signing" -Z "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null | awk '/SHA-1/ {print $3; exit}' || true)"
fi
if [[ -z "$SIGN_IDENTITY" ]]; then
  SIGN_IDENTITY="-"
  echo "Using ad-hoc signature (-)"
else
  echo "Using persistent Code Signing identity: $SIGN_IDENTITY"
fi

STAGE="/tmp/BabelFloat_sign.app"
rm -rf "$STAGE"
cp -a "$APP_DIR" "$STAGE"
xattr -cr "$STAGE"
codesign --force --deep --sign "$SIGN_IDENTITY" --identifier com.babelfloat.mac "$STAGE"
codesign --verify --deep --strict "$STAGE"
codesign --display --requirements - "$STAGE" 2>&1 | grep designated || true
rm -rf "$APP_DIR"
mv "$STAGE" "$APP_DIR"

if [[ "${1:-}" == "--dmg" ]]; then
  DMG_WORK="$(mktemp -d)"
  cp -a "$APP_DIR" "$DMG_WORK/BabelFloat.app"
  ln -s /Applications "$DMG_WORK/Applications"
  DMG_TAG="${BABELFLOAT_DMG_TAG:-v${APP_VERSION}}"
  DMG_OUT="$ROOT/dist/BabelFloat-${DMG_TAG}-macos-${ARCH_TAG}.dmg"
  rm -f "$DMG_OUT" "$ROOT/dist/BabelFloat.dmg"
  hdiutil create -volname "BabelFloat ${DMG_TAG}" -srcfolder "$DMG_WORK" -fs HFS+ -format UDZO -ov "$DMG_OUT" >/dev/null
  rm -rf "$DMG_WORK"
  echo "Created DMG: $DMG_OUT"
fi

echo ""
echo "=== DONE! Self-contained macOS app with bundled models built at: ==="
echo "  $APP_DIR"
du -sh "$APP_DIR"
