# Local Bundled Models

运行 `python3 scripts/fetch_models.py` 自动下载以下模型到此目录，并在打包三端安装包时直接内嵌：

1. `silero_vad.onnx` (~2 MB) — Silero VAD v5
2. `sense-voice/` (~230 MB) — SenseVoice-Small int8 ONNX (`model.int8.onnx` + `tokens.txt`)
3. `translator/` (~450 MB ~ 1.0 GB) — 端侧 GGUF 量化翻译模型（默认 `Qwen2.5-1.5B-Instruct-Q4_K_M.gguf`，可选轻量 `Qwen2.5-0.5B-Instruct-Q4_K_M.gguf`）
