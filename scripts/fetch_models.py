#!/usr/bin/env python3
"""
Download and verify local models for BabelFloat so they can be bundled directly
into macOS (.app), Windows (installer), and Android (.apk) builds.

Usage:
  python3 scripts/fetch_models.py            # Default (SenseVoice-Small int8 + Qwen2.5-1.5B Q4_K_M + Silero VAD)
  python3 scripts/fetch_models.py --lite     # Lighter MT model (Qwen2.5-0.5B Q4_K_M)
  python3 scripts/fetch_models.py --mirror   # Use hf-mirror.com for faster downloads in China
"""

import argparse
import shutil
import subprocess
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODELS_DIR = ROOT / "models"


def download(url: str, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.exists() and dst.stat().st_size > 0:
        print(f"[skip] already exists: {dst}")
        return
    tmp = dst.with_suffix(dst.suffix + ".part")
    print(f"[download] {url}\n        -> {dst}")
    subprocess.run(
        ["curl", "-fL", "--retry", "3", "-C", "-", "-o", str(tmp), url],
        check=True,
    )
    tmp.rename(dst)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--lite", action="store_true", help="Use Qwen2.5-0.5B instead of 1.5B")
    parser.add_argument("--mirror", action="store_true", help="Use hf-mirror.com")
    parser.add_argument("--asr-only", action="store_true", help="Only fetch VAD + SenseVoice ASR")
    args = parser.parse_args()

    hf_host = "https://hf-mirror.com" if args.mirror else "https://huggingface.co"

    # 1) Silero VAD v5 (~2 MB)
    vad_url = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx"
    download(vad_url, MODELS_DIR / "silero_vad.onnx")

    # 2) SenseVoice-Small int8 ONNX (~230 MB)
    sv_dir = MODELS_DIR / "sense-voice"
    if not (sv_dir / "model.int8.onnx").exists():
        archive = MODELS_DIR / "sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17.tar.bz2"
        sv_url = (
            "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
            "sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17.tar.bz2"
        )
        download(sv_url, archive)
        print(f"[extract] {archive}")
        with tarfile.open(archive, "r:bz2") as tf:
            tf.extractall(MODELS_DIR)
        extracted = MODELS_DIR / "sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17"
        sv_dir.mkdir(parents=True, exist_ok=True)
        for name in ("model.int8.onnx", "tokens.txt"):
            shutil.move(str(extracted / name), str(sv_dir / name))
        shutil.rmtree(extracted, ignore_errors=True)
        archive.unlink(missing_ok=True)
    else:
        print(f"[skip] SenseVoice already extracted in {sv_dir}")

    # 2b) Whisper Large-v3-Turbo Q5_0 (~547 MB, best for mixed Chinese-English & technical hotwords)
    whisper_file = "ggml-large-v3-turbo-q5_0.bin"
    whisper_url = f"{hf_host}/ggerganov/whisper.cpp/resolve/main/{whisper_file}"
    download(whisper_url, MODELS_DIR / "whisper" / whisper_file)

    # 3) Local GGUF Translation Model (Default: Tencent HY-MT1.5-1.8B dedicated translator)
    if not args.asr_only:
        if args.lite:
            mt_file = "qwen2.5-0.5b-instruct-q4_k_m.gguf"
            mt_url = f"{hf_host}/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/{mt_file}"
        else:
            mt_file = "HY-MT1.5-1.8B-Q4_K_M.gguf"
            mt_url = f"{hf_host}/tencent/HY-MT1.5-1.8B-GGUF/resolve/main/{mt_file}"
        download(mt_url, MODELS_DIR / "translator" / mt_file)

    print("\nAll models ready in:", MODELS_DIR)


if __name__ == "__main__":
    main()
