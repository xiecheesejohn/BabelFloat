<div align="center">

<img src="assets/AppIcon_1024.png" width="88" height="88" alt="BabelFloat Icon" />

# BabelFloat

**Cross-platform real-time ASR, low-latency simultaneous translation & immersive floating bilingual subtitle assistant**

Supports **macOS / Windows / Linux / Android** · **Chinese / English UI switcher** · Offline local models & Cloud APIs

[简体中文](README.md) | English

[![Release](https://img.shields.io/github/v/release/xiecheesejohn/BabelFloat?color=22c55e&label=Download%20Latest)](https://github.com/xiecheesejohn/BabelFloat/releases/latest)
[![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Windows%20%7C%20Linux%20%7C%20Android-38bdf8)](https://github.com/xiecheesejohn/BabelFloat/releases/latest)

</div>

---

## Live Demo

<p align="center">
  <img src="docs/media/demo.gif" width="860" alt="BabelFloat live bilingual floating subtitle demo" />
</p>

## Key Features

- **Immersive Floating Bilingual Subtitles**: Borderless cinema subtitle bar and frosted glass card modes, adjustable **1–6 visible context lines** (defaults to 2), hover toolbar, always-on-top, and click-through lock.
- **Dual-Track System Audio + Microphone Capture**: Zero virtual audio drivers needed — built-in system loopback on macOS (`ScreenCaptureKit`), Windows (`WASAPI Loopback`), Linux (`PulseAudio/PipeWire`), and Android (`MediaProjection`), plus Acoustic Echo Cancellation (AEC).
- **Local Offline / Cloud API / Custom OpenAI Providers**:
  - **100% Offline**: Silero VAD v5 + SenseVoice-Small / Whisper + Tencent HY-MT1.5 GGUF (Apple Silicon Metal accelerated).
  - **Cloud & Custom APIs**: Built-in SiliconFlow, Groq, DeepSeek, local Ollama, plus any OpenAI-compatible endpoint; 3-way concurrent streaming translation with automatic local fallback.
- **11 Built-in Domain Hotword & Glossary Packs**: Livestream memes & chat slang (`Chat → 水友们`, `Cooked`, `Skill issue`), **CS2 esports pro IDs, CN player nicknames & callouts** (`ZywOo`, `donk`, `m0NESY`, `JamYoung/小鞠`, `z4kr/三叶`, `TYLOO`, `Mirage`), gaming/esports, ACG/VTuber, geography & natural resources, world countries & places, IT/AI, finance, and custom hotwords.
- **Instant Chinese / English UI Switching**: 1-click live language switching between Simplified Chinese (`中文`) and `English` across every platform with zero restart.
- **History, 1-Click Direct Copy & Multi-Format Export**: Automatically saves sessions with clock-synced 16 kHz WAV recordings, supports direct text selection and 1-click copying of translations, bilingual text, and formatted `SRT / VTT / MD / TXT` subtitles, plus full-text search, bidirectional context refinement, and `.wav` export.

## Screenshots

| Floating Bilingual Subtitles | Live Dual-Track Console |
| :---: | :---: |
| <img src="docs/media/floating-subtitle.png" alt="Floating Bilingual Subtitles" /> | <img src="docs/media/live-console.png" alt="Live Dual-Track Console" /> |

| Multi-Engine & Custom API Setup | Domain Hotwords & Livestream Glossaries |
| :---: | :---: |
| <img src="docs/media/model-config.png" alt="Multi-Engine & Custom API Setup" /> | <img src="docs/media/hotwords.png" alt="Domain Hotwords & Livestream Glossaries" /> |

## Download & Install

Grab the installer for your platform from the [**Releases page**](https://github.com/xiecheesejohn/BabelFloat/releases/latest) (lightweight packages work out of the box with Cloud APIs, or download offline models on demand inside **Settings**):

- **macOS (Apple Silicon)**: `BabelFloat-macos-arm64.dmg`
- **Windows (x64)**: `BabelFloat-windows-x64.zip`
- **Linux (x64)**: `BabelFloat-linux-x64.tar.gz`
- **Android (arm64-v8a)**: `BabelFloat-android-arm64.apk`
