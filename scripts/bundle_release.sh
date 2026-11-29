#!/usr/bin/env bash
set -euo pipefail

# Local cross-platform helper script for staging Rust libs & optional models.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODELS_SRC="$ROOT/models"
TARGET="${1:-macos}"
BUNDLE_MODELS="${BUNDLE_MODELS:-0}"

echo "=== Staging BabelFloat ($TARGET, BUNDLE_MODELS=$BUNDLE_MODELS) ==="

case "$TARGET" in
  macos)
    (cd "$ROOT/rust" && cargo build --release -p babel-bridge -p babel-whisper)
    bash "$ROOT/macos-app/build_mac_app.sh"
    ;;
  linux)
    (cd "$ROOT/rust" && cargo build --release -p babel-bridge -p babel-whisper)
    (cd "$ROOT/app" && flutter build linux --release)
    BUNDLE_LIB="$ROOT/app/build/linux/x64/release/bundle/lib"
    mkdir -p "$BUNDLE_LIB"
    cp -f "$ROOT/rust/target/release/libbabel_bridge.so" "$BUNDLE_LIB/"
    cp -f "$ROOT/rust/target/release/libbabel_whisper.so" "$BUNDLE_LIB/" || true
    for lib in "$ROOT"/rust/target/release/deps/libsherpa-onnx*.so* "$ROOT"/rust/target/release/deps/libonnxruntime*.so*; do
      [[ -e "$lib" ]] && cp -af "$lib" "$BUNDLE_LIB/"
    done
    if [[ "$BUNDLE_MODELS" == "1" && -d "$MODELS_SRC" ]]; then
      mkdir -p "$ROOT/app/build/linux/x64/release/bundle/data/models"
      rsync -a --delete "$MODELS_SRC/" "$ROOT/app/build/linux/x64/release/bundle/data/models/"
    fi
    echo "Linux bundle ready at: $ROOT/app/build/linux/x64/release/bundle"
    ;;
  windows)
    echo "On Windows run:"
    echo "  cd rust && cargo build --release -p babel-bridge -p babel-whisper"
    echo "  cd app && flutter build windows --release"
    echo "Then copy babel_bridge.dll, babel_whisper.dll, sherpa-onnx-c-api.dll, onnxruntime.dll into app/build/windows/x64/runner/Release/"
    ;;
  android)
    echo "Build Android native libs with cargo-ndk:"
    echo "  cd rust && cargo ndk -t arm64-v8a --platform 29 -o ../app/android/app/src/main/jniLibs build --release -p babel-bridge --no-default-features --features local-asr"
    echo "Then run: cd app && flutter build apk --release --target-platform android-arm64"
    ;;
  *)
    echo "Usage: $0 [macos|linux|windows|android]"
    exit 1
    ;;
esac
