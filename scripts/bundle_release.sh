#!/usr/bin/env bash
set -euo pipefail

# Bundles Rust native engine + local models directly into macOS / Windows / Android app packages.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODELS_SRC="$ROOT/models"

if [[ ! -f "$MODELS_SRC/silero_vad.onnx" || ! -f "$MODELS_SRC/sense-voice/model.int8.onnx" ]]; then
  echo "Models missing in $MODELS_SRC. Fetching now..."
  python3 "$ROOT/scripts/fetch_models.py" --mirror
fi

TARGET="${1:-macos}"
echo "=== Building BabelFloat ($TARGET) with bundled local models ==="

case "$TARGET" in
  macos)
    (cd "$ROOT/rust" && cargo build --release -p babel-bridge)
    mkdir -p "$ROOT/app/macos/Runner/Resources/models"
    rsync -a --delete "$MODELS_SRC/" "$ROOT/app/macos/Runner/Resources/models/"
    mkdir -p "$ROOT/app/macos/Frameworks"
    cp "$ROOT/rust/target/release/libbabel_bridge.dylib" "$ROOT/app/macos/Frameworks/"
    echo "macOS resources & dylib staged. Run: cd app && flutter build macos --release"
    ;;
  android)
    mkdir -p "$ROOT/app/android/app/src/main/assets/models"
    rsync -a --delete "$MODELS_SRC/" "$ROOT/app/android/app/src/main/assets/models/"
    echo "Android models staged into assets/models (noCompress enabled in Gradle)."
    echo "Build Android Rust lib with cargo-ndk: cargo ndk -t arm64-v8a -o app/android/app/src/main/jniLibs build --release -p babel-bridge"
    echo "Then run: cd app && flutter build apk --release"
    ;;
  windows)
    mkdir -p "$ROOT/app/windows/runner/resources/models"
    rsync -a --delete "$MODELS_SRC/" "$ROOT/app/windows/runner/resources/models/"
    echo "Windows models staged. Build babel-bridge.dll on Windows and run: flutter build windows --release"
    ;;
  *)
    echo "Usage: $0 [macos|android|windows]"
    exit 1
    ;;
esac
