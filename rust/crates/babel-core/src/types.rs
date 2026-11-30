use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::path::PathBuf;

/// Canonical internal audio sample rate (16 kHz mono f32).
pub const TARGET_SAMPLE_RATE: u32 = 16_000;

/// Which audio stream a chunk or subtitle came from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AudioSourceKind {
    System,
    Microphone,
}

impl AudioSourceKind {
    pub fn label_zh(&self) -> &'static str {
        match self {
            AudioSourceKind::System => "系统",
            AudioSourceKind::Microphone => "我",
        }
    }
}

/// User-selected capture mode.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AudioCaptureMode {
    SystemOnly,
    MicrophoneOnly,
    SystemAndMicrophone,
}

impl Default for AudioCaptureMode {
    fn default() -> Self {
        Self::SystemAndMicrophone
    }
}

/// Enumerated microphone / audio input device.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioDeviceInfo {
    pub id: String,
    pub name: String,
    pub is_default: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SubtitleStatus {
    Draft,
    Final,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum RevisionKind {
    #[default]
    None,
    /// Retroactively refined by Pass-2 ASR or bidirectional lookback context attention.
    AutoLookback,
    /// Manually edited by the user in the UI.
    Manual,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SubtitleSegment {
    pub id: u64,
    pub session_id: String,
    pub source: AudioSourceKind,
    pub start_ms: u64,
    pub end_ms: u64,
    pub detected_lang: String,
    pub target_lang: String,
    pub source_text: String,
    pub translated_text: String,
    pub status: SubtitleStatus,
    /// Previous source text before the latest retroactive revision (shown in diff view).
    #[serde(default)]
    pub prev_source_text: Option<String>,
    /// Previous translated text before the latest retroactive revision (shown in diff view).
    #[serde(default)]
    pub prev_translated_text: Option<String>,
    #[serde(default)]
    pub revision_count: u32,
    #[serde(default)]
    pub revision_kind: RevisionKind,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SessionInfo {
    pub id: String,
    pub title: String,
    pub created_at: DateTime<Utc>,
    pub duration_ms: u64,
    pub audio_path: Option<String>,
    pub target_lang: String,
    pub capture_mode: AudioCaptureMode,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExportSubtitleFormat {
    Srt,
    Vtt,
    Markdown,
    Txt,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExportSubtitleTrack {
    BilingualTranslatedFirst,
    BilingualSourceFirst,
    TranslatedOnly,
    SourceOnly,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EngineState {
    Idle,
    Starting,
    Running,
    Paused,
    Stopped,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", content = "data", rename_all = "snake_case")]
pub enum SubtitleEvent {
    SegmentUpdated(SubtitleSegment),
    AudioLevel { source: AudioSourceKind, rms: f32 },
    StateChanged(EngineState),
    SessionStarted(SessionInfo),
    SessionEnded { session_id: String, duration_ms: u64 },
    Error(String),
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AudioChunk {
    pub source: AudioSourceKind,
    /// Mono 16kHz f32 PCM samples in [-1.0, 1.0].
    pub samples: Vec<f32>,
    /// Start sample index on the unified session SampleClock.
    pub start_sample: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ModelPaths {
    pub vad_model: PathBuf,
    pub asr_model: PathBuf,
    pub asr_tokens: PathBuf,
    #[serde(default)]
    pub whisper_model: Option<PathBuf>,
    pub mt_model: PathBuf,
}

/// Cloud API configuration (SiliconFlow / OpenAI-compatible endpoints) for cloud ASR,
/// streaming translation, and high-accuracy bidirectional semantic lookback refinement.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CloudConfig {
    /// Master switch to enable SiliconFlow cloud mode.
    #[serde(default)]
    pub enabled: bool,
    /// Provider identifier (`"siliconflow"`).
    #[serde(default = "default_cloud_provider")]
    pub provider: String,
    /// OpenAI-compatible API base URL (defaults to `"https://api.siliconflow.cn/v1"`).
    #[serde(default = "default_siliconflow_base_url")]
    pub base_url: String,
    /// User-provided SiliconFlow API Key (`sk-...`).
    #[serde(default)]
    pub api_key: String,
    /// Route Pass-2 ASR through SiliconFlow `/audio/transcriptions`.
    #[serde(default = "default_true")]
    pub use_cloud_asr: bool,
    /// SiliconFlow ASR model ID (e.g., `"FunAudioLLM/SenseVoiceSmall"` or `"TeleAI/TeleSpeechASR"`).
    #[serde(default = "default_siliconflow_asr_model")]
    pub asr_model: String,
    /// Route live translation and bidirectional lookback semantic refinement through SiliconFlow `/chat/completions`.
    #[serde(default = "default_true")]
    pub use_cloud_mt: bool,
    /// SiliconFlow translation/LLM model ID (e.g., `"tencent/Hunyuan-MT-7B"` or `"Qwen/Qwen2.5-7B-Instruct"`).
    #[serde(default = "default_siliconflow_mt_model")]
    pub mt_model: String,
    /// Automatically fall back to local models when the cloud API returns errors or rate limits.
    #[serde(default = "default_true")]
    pub fallback_to_local: bool,
}

impl Default for CloudConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            provider: default_cloud_provider(),
            base_url: default_siliconflow_base_url(),
            api_key: String::new(),
            use_cloud_asr: true,
            asr_model: default_siliconflow_asr_model(),
            use_cloud_mt: true,
            mt_model: default_siliconflow_mt_model(),
            fallback_to_local: true,
        }
    }
}

impl CloudConfig {
    /// Returns true for local OpenAI-compatible servers (Ollama, LM Studio, vLLM,
    /// faster-whisper-server) that typically do not require an API key.
    pub fn is_local_endpoint(&self) -> bool {
        let lower = self.base_url.trim().to_lowercase();
        lower.contains("://localhost")
            || lower.contains("://127.0.0.1")
            || lower.contains("://0.0.0.0")
            || lower.contains("://[::1]")
            || lower.contains(".local:")
            || lower.contains(".local/")
    }

    pub fn has_auth_ready(&self) -> bool {
        !self.api_key.trim().is_empty() || self.is_local_endpoint()
    }

    pub fn is_asr_active(&self) -> bool {
        self.enabled
            && self.use_cloud_asr
            && !self.asr_model.trim().is_empty()
            && self.has_auth_ready()
    }

    pub fn is_mt_active(&self) -> bool {
        self.enabled
            && self.use_cloud_mt
            && !self.mt_model.trim().is_empty()
            && self.has_auth_ready()
    }
}

fn default_cloud_provider() -> String {
    "siliconflow".to_string()
}

fn default_siliconflow_base_url() -> String {
    "https://api.siliconflow.cn/v1".to_string()
}

fn default_siliconflow_asr_model() -> String {
    "FunAudioLLM/SenseVoiceSmall".to_string()
}

fn default_siliconflow_mt_model() -> String {
    "Qwen/Qwen2.5-7B-Instruct".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PipelineConfig {
    /// Preferred ASR backend: `"auto"`, `"whisper"`, or `"sensevoice"`.
    #[serde(default = "default_auto")]
    pub asr_engine: String,
    /// Source speech language: `"auto"`, `"zh"`, `"en"`, `"ja"`, `"ko"`.
    #[serde(default = "default_auto")]
    pub source_lang: String,
    pub target_lang: String,
    pub capture_mode: AudioCaptureMode,
    /// `None` means use the OS default microphone.
    pub selected_mic_id: Option<String>,
    /// Whether to record audio to WAV during the session.
    pub record_audio: bool,
    /// Directory for SQLite database and session recordings.
    pub data_dir: PathBuf,
    pub models: ModelPaths,
    /// Minimum silence duration (ms) before committing a speech segment.
    pub endpoint_silence_ms: u64,
    /// Maximum segment duration (ms) before forcing a commit.
    pub max_segment_ms: u64,
    /// Interval (ms) between interim draft ASR updates while speaking.
    pub draft_interval_ms: u64,
    /// Enable TeamSpeak-style Acoustic Echo Suppression + text dedup when System + Mic are both active.
    #[serde(default = "default_true")]
    pub enable_aec: bool,
    /// Selected built-in domain hotword presets (e.g., `["internet", "it", "ai"]`).
    #[serde(default = "default_presets")]
    pub hotword_presets: Vec<String>,
    /// User-supplied comma-separated custom hotwords.
    #[serde(default)]
    pub custom_hotwords: String,
    /// Optional SiliconFlow cloud ASR + translation configuration.
    #[serde(default)]
    pub cloud: CloudConfig,
}

fn default_true() -> bool {
    true
}

fn default_auto() -> String {
    "auto".to_string()
}

fn default_presets() -> Vec<String> {
    vec![
        "ai".to_string(),
        "cs2".to_string(),
        "livestream_memes".to_string(),
        "gaming".to_string(),
        "geo_resources".to_string(),
        "world_places".to_string(),
        "internet".to_string(),
        "it".to_string(),
    ]
}

impl Default for PipelineConfig {
    fn default() -> Self {
        Self {
            asr_engine: "auto".to_string(),
            source_lang: "auto".to_string(),
            target_lang: "zh".to_string(),
            capture_mode: AudioCaptureMode::SystemAndMicrophone,
            selected_mic_id: None,
            record_audio: true,
            data_dir: PathBuf::from("./babel_data"),
            models: ModelPaths {
                vad_model: PathBuf::from("models/silero_vad.onnx"),
                asr_model: PathBuf::from("models/sense-voice/model.int8.onnx"),
                asr_tokens: PathBuf::from("models/sense-voice/tokens.txt"),
                whisper_model: Some(PathBuf::from("models/whisper/ggml-large-v3-turbo-q5_0.bin")),
                mt_model: PathBuf::from("models/translator/HY-MT1.5-1.8B-Q4_K_M.gguf"),
            },
            endpoint_silence_ms: 420,
            max_segment_ms: 4_500,
            draft_interval_ms: 240,
            enable_aec: true,
            hotword_presets: default_presets(),
            custom_hotwords: String::new(),
            cloud: CloudConfig::default(),
        }
    }
}
