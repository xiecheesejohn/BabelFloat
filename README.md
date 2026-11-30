<div align="center">

<img src="assets/AppIcon_1024.png" width="88" height="88" alt="BabelFloat Icon" />

# BabelFloat

**跨平台实时语音识别、低延迟同声翻译与沉浸式双语悬浮字幕助手**

支持 **macOS / Windows / Linux / Android** · **中文 / English 双语界面一键切换** · 离线本地模型与云端 API 自由切换

简体中文 | [English](README_EN.md)

[![Release](https://img.shields.io/github/v/release/xiecheesejohn/BabelFloat?color=22c55e&label=下载最新版本)](https://github.com/xiecheesejohn/BabelFloat/releases/latest)
[![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Windows%20%7C%20Linux%20%7C%20Android-38bdf8)](https://github.com/xiecheesejohn/BabelFloat/releases/latest)

</div>

---

## 使用演示

<p align="center">
  <img src="docs/media/demo.gif" width="860" alt="BabelFloat 实时双语悬浮字幕使用演示" />
</p>

## 核心功能

- **沉浸式悬浮双语字幕**：支持无边框电影字幕条与磨砂卡片双模式，**1–6 句上下文可调**（默认 2 句），悬停浮现快捷控制栏，支持置顶与鼠标穿透防误触。
- **系统声音 + 麦克风双轨内录**：无需虚拟声卡，开箱支持 macOS（ScreenCaptureKit）、Windows（WASAPI Loopback）、Linux（PulseAudio/PipeWire）、Android（MediaProjection）系统内录与麦克风同步采集，自带外放回声消除（AEC）。
- **离线本地 / 云端 API / 自定义模型自由切换**：
  - **本地离线**：Silero VAD v5 + SenseVoice-Small / Whisper + 腾讯 HY-MT1.5 GGUF（Apple Silicon 支持 Metal 加速）。
  - **云端 & 自定义接入**：内置硅基流动、Groq、DeepSeek、本机 Ollama，并支持任意 OpenAI 兼容接口；3 并发流式翻译与超时自动回退。
- **11 大专业词库与直播热梗翻译**：覆盖直播弹幕黑话（如 `Chat → 水友们`）、**CS2 职业选手 ID / 国内选手代称与赛事术语**（如 `ZywOo → 载物`、`JamYoung → 小鞠`、`z4kr → 三叶`）、电竞游戏、二次元/VTuber、地理资源、世界各国地名、IT/AI、金融与专业术语，支持自定义热词。
- **中/英文界面即时切换**：全平台支持简体中文与 English 界面一键热切换（侧边栏 / 顶栏 / 设置页 / 菜单栏），无需重启。
- **历史记录、一键复制与多格式导出**：自动保存会话与 16 kHz 同步 WAV 录音，支持文本划选与一键直接复制译文、双语全文及 `SRT / VTT / MD / TXT` 字幕内容，支持检索、全文语境润色并导出字幕与 `.wav`。

## 界面截图

| 悬浮双语字幕 | 实时双轨控制台 |
| :---: | :---: |
| <img src="docs/media/floating-subtitle.png" alt="悬浮双语字幕" /> | <img src="docs/media/live-console.png" alt="实时双轨控制台" /> |

| 多引擎与自定义 API 配置 | 专业词库与直播热梗 |
| :---: | :---: |
| <img src="docs/media/model-config.png" alt="模型与 API 配置" /> | <img src="docs/media/hotwords.png" alt="专业词库与直播热梗" /> |

## 下载安装

前往 [**Releases 页面**](https://github.com/xiecheesejohn/BabelFloat/releases/latest) 下载对应平台安装包（轻量包开箱即支持云端 API，也可在应用内「模型与设置」一键按需下载离线模型）：

- **macOS (Apple Silicon)**：`BabelFloat-macos-arm64.dmg`
- **Windows (x64)**：`BabelFloat-windows-x64.zip`
- **Linux (x64)**：`BabelFloat-linux-x64.tar.gz`
- **Android (arm64-v8a)**：`BabelFloat-android-arm64.apk`
