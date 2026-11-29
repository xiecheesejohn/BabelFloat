# BabelFloat

跨平台实时语音识别（ASR）+ 低延迟同声翻译 + 仿 OPPO 实时字幕悬浮窗软件，支持 **macOS / Windows / Linux / Android** 四端，支持 **100% 本地离线推理** 与 **云端 / 自定义 OpenAI 兼容模型** 自由切换。

## 核心特性

- **双引擎自由切换（本地离线 / 云端加速 / 自定义 API）**
  - **本地离线引擎**：Silero VAD v5 + SenseVoice-Small (int8 ONNX) + Whisper + HY-MT1.5 / Qwen2.5 GGUF（llama.cpp，macOS 支持 Metal GPU 加速 + KV-Cache 前缀复用）
  - **云端低延迟引擎**：内置硅基流动（SiliconFlow）、Groq、DeepSeek、OpenAI / 兼容代理、本地 Ollama / LM Studio 及自定义 OpenAI-Compatible 模型配置；3 并发流式翻译池 + 连接保活 + 超时自动降级本地引擎
- **四端系统声音内录 + 麦克风双轨采集**
  - **macOS**：原生 ScreenCaptureKit（无需虚拟声卡）+ CoreAudio 麦克风 + 原生 SwiftUI/AppKit 悬浮窗
  - **Windows**：原生 WASAPI Loopback 系统内录 + 麦克风 + Win32 置顶/鼠标穿透悬浮窗
  - **Linux**：PulseAudio / PipeWire `@DEFAULT_MONITOR@` 系统内录 + ALSA 麦克风 + GTK3 置顶/穿透悬浮窗
  - **Android**：MediaProjection `AudioPlaybackCapture` 系统声音内录 + `AudioRecord` 麦克风 + 原生 `SubtitleOverlayService` 全局悬浮窗
- **实时双语悬浮字幕**
  - 可调 **1–6 句上下文同屏显示**（默认 2 句）、草稿实时流式翻译 + 定稿精修 + 跨句语境回看润色
  - 10 大专业热词与翻译术语库（AI/开发、直播热梗、VTuber/二次元、电竞游戏、地理资源、世界各国地名、金融、医学、法律等）
- **会话持久化、修订与多格式导出**
  - SQLite 会话历史 + WAV 同步录音 + 一键导出 `.srt` / `.vtt` / `.md` / `.txt`（双语 / 仅译文 / 仅原文）
  - 持久化诊断日志（按阶段耗时统计），便于排查网络或识别瓶颈

## 目录结构

```text
BabelFloat/
├── rust/                  # 跨平台 Rust 核心引擎 (Cargo Workspace)
│   └── crates/
│       ├── babel-core/    # 统一时钟、双轨流水线、AEC、热词与术语库、诊断日志
│       ├── babel-audio/   # 跨平台音频采集 (CoreAudio / WASAPI / PulseAudio-PipeWire / Android 外部推流)
│       ├── babel-asr/     # Silero VAD v5 + SenseVoice ONNX + Whisper + 云端 ASR
│       ├── babel-mt/      # 本地 GGUF (llama.cpp) + 云端/自定义 OpenAI 兼容 SSE 流式翻译
│       ├── babel-storage/ # SQLite 会话存储 + WAV 录音 + SRT/VTT/MD/TXT 导出
│       ├── babel-whisper/ # Whisper 动态推理模块
│       ├── babel-bridge/  # 跨平台 C ABI / FFI 动态库 (dylib / dll / so)
│       └── babel-cli/     # 本地验证与压测 CLI
├── macos-app/             # macOS 原生 SwiftUI/AppKit 客户端与签名打包脚本
├── app/                   # Flutter 跨平台客户端 (Windows / Linux / Android / macOS)
├── scripts/               # 本地离线模型下载与打包脚本
└── .github/workflows/     # 四端自动编译与发布 CI/CD
```

## 快速开始

### 1. 下载本地离线模型（可选，纯云端模式可跳过）
```bash
python3 scripts/fetch_models.py --mirror
```

### 2. 编译 Rust 核心引擎
```bash
cd rust
cargo test --release -p babel-core -p babel-asr -p babel-mt -p babel-storage
cargo build --release -p babel-bridge
```

### 3. 构建各平台客户端
- **macOS（原生 SwiftUI/AppKit）**：
  ```bash
  bash macos-app/build_mac_app.sh
  ```
- **Windows / Linux / Android（Flutter + Rust FFI）**：
  可直接使用 GitHub Actions 产出的四端安装包，或在本机对应平台运行 `flutter build windows|linux|apk --release`。
