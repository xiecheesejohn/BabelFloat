use anyhow::Result;
use babel_core::{AsrRecognizer, AsrResult, CloudConfig, VadDetector};
use parking_lot::Mutex;
use std::ffi::{CStr, CString};
use std::io::Cursor;
use std::os::raw::{c_char, c_int, c_void};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tracing::{info, warn};

/// Fast energy-based VAD fallback used only when `silero_vad.onnx` is missing.
pub struct EnergyVad {
    rms_threshold: f32,
}

impl EnergyVad {
    pub fn new(rms_threshold: f32) -> Self {
        Self { rms_threshold }
    }
}

impl Default for EnergyVad {
    fn default() -> Self {
        Self::new(0.015)
    }
}

impl VadDetector for EnergyVad {
    fn speech_probability(&self, samples_16k: &[f32]) -> Result<f32> {
        if samples_16k.is_empty() {
            return Ok(0.0);
        }
        let sum_sq: f32 = samples_16k.iter().map(|s| s * s).sum();
        let rms = (sum_sq / samples_16k.len() as f32).sqrt();
        let prob = (rms / (self.rms_threshold * 2.0)).clamp(0.0, 1.0);
        Ok(prob)
    }

    fn threshold(&self) -> f32 {
        0.5
    }
}

pub struct StubAsrRecognizer;

impl AsrRecognizer for StubAsrRecognizer {
    fn transcribe_with_context(
        &self,
        samples_16k: &[f32],
        _context_hint: Option<&str>,
        _lang_hint: Option<&str>,
    ) -> Result<AsrResult> {
        let secs = samples_16k.len() as f32 / 16_000.0;
        Ok(AsrResult {
            text: format!("[本地语音片段 {:.1}s — 请放入 Whisper 或 SenseVoice 模型]", secs),
            detected_lang: "zh".to_string(),
        })
    }
}

// ============================================================================
// Dynamically-loaded Whisper (Apple Metal / Vulkan) via isolated
// `libbabel_whisper.dylib` (prevents ggml symbol collision with llama.cpp)
// ============================================================================

type BwLoadFn = unsafe extern "C" fn(*const c_char) -> *mut c_void;
type BwFreeFn = unsafe extern "C" fn(*mut c_void);
type BwFreeStrFn = unsafe extern "C" fn(*mut c_char);
type BwTranscribeFn = unsafe extern "C" fn(
    *mut c_void,
    *const f32,
    usize,
    *const c_char,
    *const c_char,
    c_int,
) -> *mut c_char;

pub struct DynamicWhisperAsr {
    _lib: libloading::Library,
    handle: Mutex<*mut c_void>,
    fn_free: BwFreeFn,
    fn_free_str: BwFreeStrFn,
    fn_transcribe: BwTranscribeFn,
    source_lang: String,
    base_hotwords_prompt: String,
    num_threads: i32,
}

unsafe impl Send for DynamicWhisperAsr {}
unsafe impl Sync for DynamicWhisperAsr {}

impl DynamicWhisperAsr {
    pub fn load(
        model_path: &Path,
        source_lang: &str,
        base_hotwords_prompt: &str,
        num_threads: i32,
    ) -> Result<Self> {
        let lib = load_whisper_dylib()?;
        unsafe {
            let fn_load: BwLoadFn = *lib.get(b"bw_load\0")?;
            let fn_free: BwFreeFn = *lib.get(b"bw_free\0")?;
            let fn_free_str: BwFreeStrFn = *lib.get(b"bw_free_string\0")?;
            let fn_transcribe: BwTranscribeFn = *lib.get(b"bw_transcribe\0")?;

            let c_path = CString::new(model_path.to_string_lossy().as_ref())?;
            let handle = fn_load(c_path.as_ptr());
            if handle.is_null() {
                anyhow::bail!("bw_load returned null for {:?}", model_path);
            }

            Ok(Self {
                _lib: lib,
                handle: Mutex::new(handle),
                fn_free,
                fn_free_str,
                fn_transcribe,
                source_lang: source_lang.to_string(),
                base_hotwords_prompt: base_hotwords_prompt.to_string(),
                num_threads,
            })
        }
    }

    fn compose_prompt(&self, context_hint: Option<&str>, effective_lang: &str) -> String {
        let ctx = context_hint.unwrap_or("").trim();
        let base_raw = self.base_hotwords_prompt.trim();
        // When decoding Russian (`ru`), NEVER leak CJK/Japanese/Korean hotwords into Whisper's
        // initial_prompt — otherwise Whisper-Small can drift from Russian into Japanese!
        let base_owned: String;
        let base: &str = if effective_lang.eq_ignore_ascii_case("ru") {
            let filtered: Vec<&str> = base_raw
                .split(|c: char| c == ',' || c == '、')
                .map(str::trim)
                .filter(|tok| {
                    !tok.is_empty()
                        && !tok.chars().any(|c| {
                            ('\u{3040}'..='\u{30FF}').contains(&c)
                                || ('\u{FF65}'..='\u{FF9F}').contains(&c)
                                || ('\u{4E00}'..='\u{9FFF}').contains(&c)
                                || ('\u{AC00}'..='\u{D7AF}').contains(&c)
                        })
                })
                .collect();
            base_owned = if filtered.is_empty() {
                "Разговор на русском языке.".to_string()
            } else if filtered[0].contains("русском") {
                filtered.join(", ")
            } else {
                format!("Разговор на русском языке: {}", filtered.join(", "))
            };
            base_owned.as_str()
        } else {
            base_raw
        };
        // When decoding Mandarin Chinese (explicit or detected by Pass-1 consensus), ensure a
        // Simplified Chinese anchor exists so Whisper doesn't drift into Traditional Chinese.
        let zh_anchor = if effective_lang.eq_ignore_ascii_case("zh")
            && !base.contains("简体中文")
            && ctx.is_empty()
        {
            "以下是普通话简体中文对话。"
        } else {
            ""
        };
        let combined_base = match (zh_anchor.is_empty(), base.is_empty()) {
            (true, true) => String::new(),
            (false, true) => zh_anchor.to_string(),
            (true, false) => base.to_string(),
            (false, false) => format!("{zh_anchor}{base}"),
        };
        // Put hotwords BEFORE recent dialogue context so the immediately preceding
        // tokens match the active speaker's language (avoiding trailing English hotwords
        // pulling Chinese utterances into English).
        match (combined_base.is_empty(), ctx.is_empty()) {
            (true, true) => String::new(),
            (false, true) => combined_base,
            (true, false) => ctx.to_string(),
            (false, false) => format!("{combined_base}. {ctx}"),
        }
    }
}

impl Drop for DynamicWhisperAsr {
    fn drop(&mut self) {
        let h = *self.handle.lock();
        if !h.is_null() {
            unsafe { (self.fn_free)(h) };
        }
    }
}

impl AsrRecognizer for DynamicWhisperAsr {
    fn transcribe_with_context(
        &self,
        samples_16k: &[f32],
        context_hint: Option<&str>,
        lang_hint: Option<&str>,
    ) -> Result<AsrResult> {
        let h = *self.handle.lock();
        // Respect explicit user source_lang; when set to "auto", honor Pass-1
        // language consensus hint if provided (prevents short Chinese -> English flips).
        let effective_lang = if self.source_lang.is_empty()
            || self.source_lang.eq_ignore_ascii_case("auto")
        {
            lang_hint.unwrap_or("auto")
        } else {
            self.source_lang.as_str()
        };
        let c_lang = CString::new(effective_lang)?;
        let prompt = self.compose_prompt(context_hint, effective_lang);
        let c_prompt = CString::new(prompt.as_str())?;
        let raw_ptr = unsafe {
            (self.fn_transcribe)(
                h,
                samples_16k.as_ptr(),
                samples_16k.len(),
                c_lang.as_ptr(),
                c_prompt.as_ptr(),
                self.num_threads,
            )
        };
        if raw_ptr.is_null() {
            return Ok(AsrResult {
                text: String::new(),
                detected_lang: self.source_lang.clone(),
            });
        }
        let combined = unsafe { CStr::from_ptr(raw_ptr).to_string_lossy().into_owned() };
        unsafe { (self.fn_free_str)(raw_ptr) };

        let mut parts = combined.splitn(2, '\n');
        let lang = parts.next().unwrap_or("auto").trim().to_string();
        let text = parts.next().unwrap_or("").trim().to_string();
        Ok(AsrResult {
            text,
            detected_lang: if lang.is_empty() { "auto".to_string() } else { lang },
        })
    }
}

fn load_whisper_dylib() -> Result<libloading::Library> {
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            candidates.push(dir.join("libbabel_whisper.dylib"));
            candidates.push(dir.join("../Frameworks/libbabel_whisper.dylib"));
            candidates.push(dir.join("babel_whisper.dll"));
            candidates.push(dir.join("libbabel_whisper.so"));
            candidates.push(dir.join("lib/libbabel_whisper.so"));
        }
    }
    candidates.push(PathBuf::from("target/release/libbabel_whisper.dylib"));
    candidates.push(PathBuf::from("libbabel_whisper.dylib"));
    candidates.push(PathBuf::from("babel_whisper.dll"));
    candidates.push(PathBuf::from("libbabel_whisper.so"));

    for path in candidates {
        if path.exists() {
            // Load with default RTLD_LOCAL so ggml symbols stay isolated from llama.cpp!
            if let Ok(lib) = unsafe { libloading::Library::new(&path) } {
                info!("Loaded isolated Whisper dylib from {:?}", path);
                return Ok(lib);
            }
        }
    }
    anyhow::bail!("libbabel_whisper dynamic library not found")
}

#[cfg(feature = "sherpa")]
pub mod sherpa_impl {
    use super::*;
    use sherpa_rs::sense_voice::{SenseVoiceConfig, SenseVoiceRecognizer};
    use sherpa_rs::silero_vad::{SileroVad, SileroVadConfig};

    /// Real neural Silero VAD v5 (ONNX) — accurately separates human speech from
    /// video background music, game SFX, and room ambience!
    pub struct NeuralSileroVad {
        inner: Mutex<SileroVadState>,
    }

    struct SileroVadState {
        vad: SileroVad,
        pending: Vec<f32>,
    }

    impl NeuralSileroVad {
        pub fn load(model_path: &Path) -> Result<Self> {
            let cfg = SileroVadConfig {
                model: model_path.to_string_lossy().into_owned(),
                // Keep internal silence tail tight (0.06s) so pipeline.rs's `endpoint_silence_ms`
                // is the single source of truth — shaves ~250ms off every utterance!
                min_silence_duration: 0.06,
                min_speech_duration: 0.10,
                max_speech_duration: 15.0,
                threshold: 0.45,
                sample_rate: 16_000,
                window_size: 512,
                provider: Some("cpu".to_string()),
                num_threads: Some(1),
                debug: false,
            };
            let vad = SileroVad::new(cfg, 10.0)
                .map_err(|e| anyhow::anyhow!("failed to init Silero VAD v5: {e}"))?;
            Ok(Self {
                inner: Mutex::new(SileroVadState {
                    vad,
                    pending: Vec::with_capacity(2048),
                }),
            })
        }
    }

    impl VadDetector for NeuralSileroVad {
        fn speech_probability(&self, samples_16k: &[f32]) -> Result<f32> {
            let mut st = self.inner.lock();
            st.pending.extend_from_slice(samples_16k);

            let mut detected = false;
            // Silero VAD v5 operates on exact 512-sample (32 ms) windows at 16 kHz.
            while st.pending.len() >= 512 {
                let frame: Vec<f32> = st.pending.drain(..512).collect();
                st.vad.accept_waveform(frame);
                if st.vad.is_speech() {
                    detected = true;
                }
                // Drain internal segment queue so memory stays O(1) bounded.
                while !st.vad.is_empty() {
                    st.vad.pop();
                }
            }
            if !detected && st.vad.is_speech() {
                detected = true;
            }
            Ok(if detected { 1.0 } else { 0.0 })
        }

        fn threshold(&self) -> f32 {
            0.5
        }

        fn reset(&self) {
            let mut st = self.inner.lock();
            st.pending.clear();
            st.vad.clear();
        }
    }

    pub struct SenseVoiceAsr {
        recognizer: Mutex<SenseVoiceRecognizer>,
    }

    impl SenseVoiceAsr {
        pub fn load(
            model_path: &Path,
            tokens_path: &Path,
            source_lang: &str,
            num_threads: i32,
        ) -> Result<Self> {
            let lang = if source_lang.is_empty() {
                "auto"
            } else {
                source_lang
            };
            let cfg = SenseVoiceConfig {
                model: model_path.to_string_lossy().into_owned(),
                tokens: tokens_path.to_string_lossy().into_owned(),
                language: lang.to_string(),
                use_itn: true,
                provider: Some("cpu".to_string()),
                num_threads: Some(num_threads),
                ..Default::default()
            };
            let recognizer = SenseVoiceRecognizer::new(cfg)
                .map_err(|e| anyhow::anyhow!("failed to init SenseVoice: {e}"))?;
            Ok(Self {
                recognizer: Mutex::new(recognizer),
            })
        }
    }

    impl AsrRecognizer for SenseVoiceAsr {
        fn transcribe_with_context(
            &self,
            samples_16k: &[f32],
            _context_hint: Option<&str>,
            _lang_hint: Option<&str>,
        ) -> Result<AsrResult> {
            let mut rec = self.recognizer.lock();
            let result = rec.transcribe(16_000, samples_16k);
            let clean_lang = result
                .lang
                .trim()
                .trim_start_matches("<|")
                .trim_end_matches("|>")
                .to_string();
            let clean = strip_sensevoice_special_tokens(&result.text);
            Ok(AsrResult {
                text: clean,
                detected_lang: if clean_lang.is_empty() {
                    "auto".to_string()
                } else {
                    clean_lang
                },
            })
        }
    }
}

/// Primary (Pass 2) high-accuracy ASR factory: prefers Whisper Metal with hotwords +
/// cross-sentence context, falling back to SenseVoice-Small ONNX.
pub fn build_asr_engine(
    whisper_model: Option<&Path>,
    sensevoice_model: &Path,
    sensevoice_tokens: &Path,
    source_lang: &str,
    initial_prompt: &str,
    num_threads: i32,
) -> Arc<dyn AsrRecognizer> {
    if let Some(w_path) = whisper_model {
        if w_path.exists() {
            match DynamicWhisperAsr::load(w_path, source_lang, initial_prompt, num_threads) {
                Ok(engine) => {
                    info!(
                        "Loaded Whisper Metal Pass-2 ASR from {:?} (lang={}, prompt_len={})",
                        w_path,
                        source_lang,
                        initial_prompt.len()
                    );
                    return Arc::new(engine);
                }
                Err(e) => {
                    warn!("Whisper Metal unavailable ({e}); falling back to SenseVoice");
                }
            }
        }
    }

    #[cfg(feature = "sherpa")]
    {
        if sensevoice_model.exists() && sensevoice_tokens.exists() {
            match sherpa_impl::SenseVoiceAsr::load(
                sensevoice_model,
                sensevoice_tokens,
                source_lang,
                num_threads,
            ) {
                Ok(engine) => {
                    info!("Loaded SenseVoice-Small ONNX from {:?}", sensevoice_model);
                    return Arc::new(engine);
                }
                Err(e) => {
                    warn!("Failed to load SenseVoice ONNX ({e}); falling back to stub");
                }
            }
        }
    }
    Arc::new(StubAsrRecognizer)
}

/// Ultra-fast Pass-1 Draft ASR factory (SenseVoice-Small int8 on CPU, ~35-60ms/call).
/// Runs completely off the Metal GPU so real-time drafts appear in < 0.5s while the
/// speaker is still talking, without contending with Pass-2 Whisper or HY-MT1.5!
pub fn build_draft_asr_engine(
    sensevoice_model: &Path,
    sensevoice_tokens: &Path,
    source_lang: &str,
    num_threads: i32,
) -> Option<Arc<dyn AsrRecognizer>> {
    #[cfg(feature = "sherpa")]
    {
        if sensevoice_model.exists() && sensevoice_tokens.exists() {
            match sherpa_impl::SenseVoiceAsr::load(
                sensevoice_model,
                sensevoice_tokens,
                source_lang,
                num_threads,
            ) {
                Ok(engine) => {
                    info!(
                        "Loaded Pass-1 ultra-fast Draft ASR (SenseVoice-Small CPU) from {:?}",
                        sensevoice_model
                    );
                    return Some(Arc::new(engine));
                }
                Err(e) => {
                    warn!("Failed to load Pass-1 SenseVoice Draft ASR ({e})");
                }
            }
        }
    }
    #[cfg(not(feature = "sherpa"))]
    {
        let _ = (sensevoice_model, sensevoice_tokens, source_lang, num_threads);
    }
    None
}

/// Neural Silero VAD v5 factory (creates an isolated instance per audio source so
/// System and Microphone LSTM states never collide).
pub fn build_vad_engine(vad_model_path: &Path) -> Arc<dyn VadDetector> {
    #[cfg(feature = "sherpa")]
    {
        if vad_model_path.exists() {
            match sherpa_impl::NeuralSileroVad::load(vad_model_path) {
                Ok(vad) => {
                    info!("Loaded neural Silero VAD v5 from {:?}", vad_model_path);
                    return Arc::new(vad);
                }
                Err(e) => {
                    warn!("Failed to load Silero VAD v5 ({e}); falling back to EnergyVad");
                }
            }
        }
    }
    #[cfg(not(feature = "sherpa"))]
    {
        let _ = vad_model_path;
    }
    Arc::new(EnergyVad::default())
}

// ============================================================================
// OpenAI-Compatible Cloud ASR (SiliconFlow & Groq Whisper LPU) with local fallback
// ============================================================================

pub struct SiliconFlowAsr {
    provider: String,
    is_groq: bool,
    is_whisper_api: bool,
    endpoint: String,
    api_key: String,
    model: String,
    source_lang: String,
    base_hotwords_prompt: String,
    agent: ureq::Agent,
    fallback: Option<Arc<dyn AsrRecognizer>>,
    /// Circuit breaker: after 2 consecutive cloud timeouts/errors, bypass directly to
    /// local fallback for 20s so a degraded cloud endpoint never causes 3.5s x N stalls!
    consecutive_failures: AtomicUsize,
    circuit_open_until: Mutex<Option<Instant>>,
}

impl SiliconFlowAsr {
    pub fn new(
        cloud: &CloudConfig,
        source_lang: &str,
        base_hotwords_prompt: &str,
        fallback: Option<Arc<dyn AsrRecognizer>>,
    ) -> Self {
        let is_groq = cloud.provider.eq_ignore_ascii_case("groq")
            || cloud.base_url.to_lowercase().contains("groq.com");
        let default_base = if is_groq {
            "https://api.groq.com/openai/v1"
        } else {
            "https://api.siliconflow.cn/v1"
        };
        let base = if cloud.base_url.trim().is_empty() {
            default_base
        } else {
            cloud.base_url.trim().trim_end_matches('/')
        };
        let endpoint = format!("{base}/audio/transcriptions");
        let model = if cloud.asr_model.trim().is_empty() {
            if is_groq {
                "whisper-large-v3-turbo".to_string()
            } else {
                "FunAudioLLM/SenseVoiceSmall".to_string()
            }
        } else {
            cloud.asr_model.trim().to_string()
        };
        let is_whisper_api = is_groq || model.to_lowercase().contains("whisper");
        let provider_label = if is_groq {
            "Groq".to_string()
        } else if cloud.provider.trim().is_empty() || cloud.provider.eq_ignore_ascii_case("siliconflow") {
            "SiliconFlow".to_string()
        } else {
            cloud.provider.trim().to_string()
        };
        let agent = ureq::AgentBuilder::new()
            .timeout(Duration::from_millis(3500))
            .timeout_connect(Duration::from_secs(2))
            .timeout_read(Duration::from_secs(3))
            .timeout_write(Duration::from_secs(2))
            .max_idle_connections(6)
            .max_idle_connections_per_host(6)
            .build();
        let warm_agent = agent.clone();
        let warm_url = format!("{base}/models");
        let warm_key = cloud.api_key.trim().to_string();
        std::thread::spawn(move || {
            let mut req = warm_agent.head(&warm_url).timeout(Duration::from_secs(2));
            if !warm_key.is_empty() {
                req = req.set("Authorization", &format!("Bearer {warm_key}"));
            }
            if let Ok(resp) = req.call() {
                let _ = std::io::copy(&mut resp.into_reader(), &mut std::io::sink());
            }
        });
        Self {
            provider: provider_label,
            is_groq,
            is_whisper_api,
            endpoint,
            api_key: cloud.api_key.trim().to_string(),
            model,
            source_lang: source_lang.to_string(),
            base_hotwords_prompt: base_hotwords_prompt.to_string(),
            agent,
            fallback,
            consecutive_failures: AtomicUsize::new(0),
            circuit_open_until: Mutex::new(None),
        }
    }

    fn compose_whisper_prompt(&self, context_hint: Option<&str>) -> String {
        let ctx = context_hint.unwrap_or("").trim();
        let base = self.base_hotwords_prompt.trim();
        let combined = match (base.is_empty(), ctx.is_empty()) {
            (true, true) => String::new(),
            (false, true) => base.to_string(),
            (true, false) => ctx.to_string(),
            (false, false) => format!("{base}. {ctx}"),
        };
        combined
            .chars()
            .rev()
            .take(200)
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .collect()
    }

    fn encode_wav_16k_mono(samples_16k: &[f32]) -> Result<Vec<u8>> {
        // Pad 80ms leading + 240ms trailing silence so hosted cloud encoders (especially
        // SiliconFlow FunAudioLLM/SenseVoiceSmall's server-side FSMN/CTC framing) never
        // clip the first consonant or truncate trailing digits (e.g. "4090FP16" -> "4090FP").
        const LEAD_PAD_SAMPLES: usize = 1_280; // 80 ms @ 16 kHz
        const TRAIL_PAD_SAMPLES: usize = 3_840; // 240 ms @ 16 kHz
        let spec = hound::WavSpec {
            channels: 1,
            sample_rate: 16_000,
            bits_per_sample: 16,
            sample_format: hound::SampleFormat::Int,
        };
        let total_samples = LEAD_PAD_SAMPLES + samples_16k.len() + TRAIL_PAD_SAMPLES;
        let mut cursor = Cursor::new(Vec::<u8>::with_capacity(total_samples * 2 + 64));
        {
            let mut writer = hound::WavWriter::new(&mut cursor, spec)?;
            for _ in 0..LEAD_PAD_SAMPLES {
                writer.write_sample(0i16)?;
            }
            for &s in samples_16k {
                let clamped = (s.clamp(-1.0, 1.0) * i16::MAX as f32) as i16;
                writer.write_sample(clamped)?;
            }
            for _ in 0..TRAIL_PAD_SAMPLES {
                writer.write_sample(0i16)?;
            }
            writer.finalize()?;
        }
        Ok(cursor.into_inner())
    }

    fn push_text_field(body: &mut Vec<u8>, boundary: &str, name: &str, value: &str) {
        body.extend_from_slice(format!("--{boundary}\r\n").as_bytes());
        body.extend_from_slice(
            format!("Content-Disposition: form-data; name=\"{name}\"\r\n\r\n").as_bytes(),
        );
        body.extend_from_slice(value.as_bytes());
        body.extend_from_slice(b"\r\n");
    }

    fn call_api(
        &self,
        samples_16k: &[f32],
        context_hint: Option<&str>,
        lang_hint: Option<&str>,
    ) -> Result<AsrResult> {
        let wav_bytes = Self::encode_wav_16k_mono(samples_16k)?;
        let boundary = "----BabelFloatCloudAsrBoundary9x7k";
        let mut body: Vec<u8> = Vec::with_capacity(wav_bytes.len() + 1024);

        Self::push_text_field(&mut body, boundary, "model", &self.model);

        if self.is_whisper_api {
            // OpenAI/Groq Whisper endpoints natively support deterministic decoding, hotword+context
            // prompt, language hint, and verbose_json (which returns detected language).
            Self::push_text_field(&mut body, boundary, "temperature", "0");
            if self.is_groq {
                Self::push_text_field(&mut body, boundary, "response_format", "verbose_json");
            }

            let effective_lang = if !self.source_lang.is_empty()
                && !self.source_lang.eq_ignore_ascii_case("auto")
            {
                Some(self.source_lang.as_str())
            } else {
                lang_hint.filter(|l| !l.is_empty() && !l.eq_ignore_ascii_case("auto"))
            };
            if let Some(lang) = effective_lang {
                Self::push_text_field(&mut body, boundary, "language", lang);
            }

            let prompt = self.compose_whisper_prompt(context_hint);
            if !prompt.is_empty() {
                Self::push_text_field(&mut body, boundary, "prompt", &prompt);
            }
        }

        // Audio WAV payload
        body.extend_from_slice(format!("--{boundary}\r\n").as_bytes());
        body.extend_from_slice(
            b"Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n",
        );
        body.extend_from_slice(b"Content-Type: audio/wav\r\n\r\n");
        body.extend_from_slice(&wav_bytes);
        body.extend_from_slice(b"\r\n");
        body.extend_from_slice(format!("--{boundary}--\r\n").as_bytes());

        let mut req = self.agent.post(&self.endpoint).set(
            "Content-Type",
            &format!("multipart/form-data; boundary={boundary}"),
        );
        if !self.api_key.is_empty() {
            req = req.set("Authorization", &format!("Bearer {}", self.api_key));
        }
        let resp = req
            .send_bytes(&body)
            .map_err(|e| anyhow::anyhow!("{} ASR request failed: {e}", self.provider))?;

        let val: serde_json::Value = resp
            .into_json()
            .map_err(|e| anyhow::anyhow!("{} ASR invalid JSON: {e}", self.provider))?;
        let raw_text = val
            .get("text")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim();
        let clean = strip_sensevoice_special_tokens(raw_text);
        let api_lang = val
            .get("language")
            .and_then(|v| v.as_str())
            .and_then(normalize_cloud_lang_code);

        let detected_lang = if !self.source_lang.is_empty()
            && !self.source_lang.eq_ignore_ascii_case("auto")
        {
            self.source_lang.clone()
        } else if let Some(l) = api_lang {
            l.to_string()
        } else {
            infer_language_from_text(&clean)
        };
        Ok(AsrResult {
            text: clean,
            detected_lang,
        })
    }
}

impl AsrRecognizer for SiliconFlowAsr {
    fn transcribe_with_context(
        &self,
        samples_16k: &[f32],
        context_hint: Option<&str>,
        lang_hint: Option<&str>,
    ) -> Result<AsrResult> {
        // Circuit breaker check: if cloud ASR recently failed consecutively and we have a
        // local fallback, route directly to local fallback with 0ms network stall!
        if self.fallback.is_some() {
            let bypass = {
                let guard = self.circuit_open_until.lock();
                guard.map(|until| Instant::now() < until).unwrap_or(false)
            };
            if bypass {
                if let Some(fb) = &self.fallback {
                    return fb.transcribe_with_context(samples_16k, context_hint, lang_hint);
                }
            }
        }

        let t0 = Instant::now();
        match self.call_api(samples_16k, context_hint, lang_hint) {
            Ok(res) if !res.text.is_empty() => {
                self.consecutive_failures.store(0, Ordering::Relaxed);
                *self.circuit_open_until.lock() = None;
                Ok(res)
            }
            Ok(empty) => {
                warn!(
                    "[CLOUD_ASR_EMPTY] provider={} model={} ms={} audio_ms={} fallback={}",
                    self.provider,
                    self.model,
                    t0.elapsed().as_millis(),
                    samples_16k.len() * 1000 / 16_000,
                    self.fallback.is_some()
                );
                if let Some(fb) = &self.fallback {
                    return fb.transcribe_with_context(samples_16k, context_hint, lang_hint);
                }
                Ok(empty)
            }
            Err(e) => {
                let fails = self.consecutive_failures.fetch_add(1, Ordering::Relaxed) + 1;
                if fails >= 2 && self.fallback.is_some() {
                    *self.circuit_open_until.lock() = Some(Instant::now() + Duration::from_secs(20));
                    warn!(
                        "[CLOUD_ASR_CIRCUIT_OPEN] provider={} fails={} cooldown_s=20 -> routing to local fallback",
                        self.provider, fails
                    );
                }
                warn!(
                    "[CLOUD_ASR_ERR] provider={} model={} ms={} audio_ms={} fallback={} err={}",
                    self.provider,
                    self.model,
                    t0.elapsed().as_millis(),
                    samples_16k.len() * 1000 / 16_000,
                    self.fallback.is_some(),
                    e
                );
                if let Some(fb) = &self.fallback {
                    return fb.transcribe_with_context(samples_16k, context_hint, lang_hint);
                }
                Err(e)
            }
        }
    }
}

/// Factory for OpenAI-compatible Cloud ASR (SiliconFlow / Groq Whisper) with optional local fallback.
pub fn build_cloud_asr_engine(
    cloud: &CloudConfig,
    source_lang: &str,
    initial_prompt: &str,
    fallback: Option<Arc<dyn AsrRecognizer>>,
) -> Arc<dyn AsrRecognizer> {
    info!(
        "Configured Cloud ASR (provider={}, model={}, endpoint={}, fallback={})",
        cloud.provider,
        cloud.asr_model,
        cloud.base_url,
        fallback.is_some()
    );
    Arc::new(SiliconFlowAsr::new(cloud, source_lang, initial_prompt, fallback))
}

fn normalize_cloud_lang_code(raw: &str) -> Option<&'static str> {
    match raw.trim().to_lowercase().as_str() {
        "zh" | "zh-cn" | "chinese" | "mandarin" => Some("zh"),
        "en" | "english" => Some("en"),
        "ja" | "japanese" => Some("ja"),
        "ko" | "korean" => Some("ko"),
        "fr" | "french" => Some("fr"),
        "de" | "german" => Some("de"),
        "es" | "spanish" => Some("es"),
        _ => None,
    }
}

fn strip_sensevoice_special_tokens(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(start) = rest.find("<|") {
        out.push_str(&rest[..start]);
        if let Some(end) = rest[start..].find("|>") {
            rest = &rest[start + end + 2..];
        } else {
            out.push_str(&rest[start..]);
            rest = "";
            break;
        }
    }
    out.push_str(rest);
    // Strip SenseVoice audio-event / emotion emojis (BGM 🎼, applause 👏, laughter 😀, etc.)
    // and non-speech parenthetical stage tags like `(無語)`, `(无语)`, `[Music]`, `[Applause]`.
    let no_emoji: String = out
        .chars()
        .filter(|&c| {
            !matches!(
                c,
                '\u{1F3B5}'..='\u{1F3BC}' // 🎵🎶🎼 musical notes/scores
                | '\u{1F600}'..='\u{1F64F}' // emoticons 😀😊😡😢...
                | '\u{1F44F}' // 👏 applause
                | '\u{1F922}' | '\u{1F927}' | '\u{1F92E}' // 🤢🤧🤮
                | '\u{FE0F}' // emoji variation selector
                | '♪' | '♫'
            )
        })
        .collect();
    let mut cleaned = no_emoji;
    for tag in [
        "(無語)", "（無語）", "(无语)", "（无语）", "(笑声)", "（笑声）", "(笑)", "（笑）",
        "(掌声)", "（掌声）", "(音乐)", "（音乐）", "(拍手)", "（拍手）", "(咳嗽)", "（咳嗽）",
        "[Music]", "[music]", "(Music)", "(music)", "[Applause]", "(Applause)",
        "[Laughter]", "(Laughter)", "[Silence]", "(Silence)", "[BLANK_AUDIO]",
    ] {
        cleaned = cleaned.replace(tag, "");
    }
    cleaned.trim().to_string()
}

fn infer_language_from_text(text: &str) -> String {
    let mut cjk = 0usize;
    let mut kana = 0usize;
    let mut hangul = 0usize;
    let mut latin = 0usize;
    for c in text.chars() {
        match c {
            '\u{3040}'..='\u{30FF}' | '\u{FF65}'..='\u{FF9F}' => kana += 1,
            '\u{AC00}'..='\u{D7AF}' => hangul += 1,
            '\u{4E00}'..='\u{9FFF}' => cjk += 1,
            c if c.is_ascii_alphabetic() => latin += 1,
            _ => {}
        }
    }
    if kana >= 1 {
        "ja".to_string()
    } else if hangul >= 1 {
        "ko".to_string()
    } else if cjk >= 2 && cjk * 3 >= latin {
        "zh".to_string()
    } else if latin >= 3 {
        "en".to_string()
    } else if cjk > 0 {
        "zh".to_string()
    } else {
        "auto".to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_valid_wav_and_infers_language() {
        let wav = SiliconFlowAsr::encode_wav_16k_mono(&vec![0.0f32; 1600]).unwrap();
        assert_eq!(&wav[0..4], b"RIFF");
        assert_eq!(&wav[8..12], b"WAVE");
        assert_eq!(strip_sensevoice_special_tokens("<|zh|><|NEUTRAL|>你好世界"), "你好世界");
        assert_eq!(strip_sensevoice_special_tokens("🎼Fired at the bottom.😀"), "Fired at the bottom.");
        assert_eq!(infer_language_from_text("今天在 Twitch 直播"), "zh");
        assert_eq!(infer_language_from_text("Hello world on Twitch"), "en");
        assert_eq!(infer_language_from_text("こんにちは世界"), "ja");
        assert_eq!(infer_language_from_text("自然な日本語。"), "ja");
        assert_eq!(infer_language_from_text("今日の天気"), "ja");
        assert_eq!(infer_language_from_text("안녕하세요"), "ko");
        assert_eq!(normalize_cloud_lang_code("Chinese"), Some("zh"));
        assert_eq!(normalize_cloud_lang_code("english"), Some("en"));
    }
}
