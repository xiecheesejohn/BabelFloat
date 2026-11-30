use anyhow::{Context, Result};
use babel_asr::{build_asr_engine, build_cloud_asr_engine, build_draft_asr_engine, build_vad_engine};
use babel_audio::{list_input_devices, AudioCaptureSession};
use babel_core::{
    AudioDeviceInfo, AudioSourceKind, BabelPipeline, CloudConfig, ExportSubtitleFormat,
    ExportSubtitleTrack, LookbackTranslationContext, PipelineConfig, PipelineHandle, RevisionKind,
    SessionInfo, SubtitleEvent, SubtitleSegment,
};
use babel_mt::{build_cloud_translator, build_translator, test_siliconflow_connection};
use babel_storage::{SessionStore, SubtitleExporter, WavSessionRecorder};
use chrono::Utc;
use crossbeam_channel::{bounded, Receiver, Sender};
use parking_lot::Mutex;
use std::ffi::{CStr, CString};
use std::fs::{File, OpenOptions};
use std::io::Write;
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use tracing::{error, info};
use tracing_subscriber::fmt::MakeWriter;
use uuid::Uuid;

struct SharedFileWriter {
    file: Arc<Mutex<File>>,
}

struct SharedFileGuard<'a> {
    guard: parking_lot::MutexGuard<'a, File>,
}

impl<'a> Write for SharedFileGuard<'a> {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        let n = self.guard.write(buf)?;
        let _ = self.guard.flush();
        Ok(n)
    }

    fn flush(&mut self) -> std::io::Result<()> {
        self.guard.flush()
    }
}

impl<'a> MakeWriter<'a> for SharedFileWriter {
    type Writer = SharedFileGuard<'a>;

    fn make_writer(&'a self) -> Self::Writer {
        SharedFileGuard {
            guard: self.file.lock(),
        }
    }
}

fn init_file_logging(data_dir: &Path) {
    let logs_dir = data_dir.join("logs");
    let _ = std::fs::create_dir_all(&logs_dir);
    let log_path = logs_dir.join("babelfloat.log");
    // Rotate at 5 MB so persistent diagnostic logs never bloat disk space.
    if let Ok(meta) = std::fs::metadata(&log_path) {
        if meta.len() > 5 * 1024 * 1024 {
            let rotated = logs_dir.join("babelfloat.log.1");
            let _ = std::fs::remove_file(&rotated);
            let _ = std::fs::rename(&log_path, &rotated);
        }
    }
    if let Ok(file) = OpenOptions::new().create(true).append(true).open(&log_path) {
        let writer = SharedFileWriter {
            file: Arc::new(Mutex::new(file)),
        };
        let _ = tracing_subscriber::fmt()
            .with_env_filter("info")
            .with_ansi(false)
            .with_thread_names(true)
            .with_target(false)
            .with_writer(writer)
            .try_init();
        info!("=== BabelFloat logging initialized: {} ===", log_path.display());
    } else {
        let _ = tracing_subscriber::fmt()
            .with_env_filter("info")
            .with_ansi(false)
            .try_init();
    }
}

struct ActiveRun {
    session_id: String,
    pipeline: Arc<Mutex<Option<PipelineHandle>>>,
    audio_path: Option<String>,
    // Keep desktop audio capture session on a dedicated owner thread so !Send cpal::Stream stays safe.
    capture_stop_tx: Option<Sender<()>>,
}

pub struct BabelController {
    data_dir: PathBuf,
    store: Arc<SessionStore>,
    event_tx: Sender<SubtitleEvent>,
    event_rx: Receiver<SubtitleEvent>,
    active: Mutex<Option<ActiveRun>>,
    /// Cached local translator reused for instant manual re-translation of edited segments.
    cached_translator: Mutex<Option<(PathBuf, Arc<dyn babel_core::Translator>)>>,
}

impl BabelController {
    pub fn new(data_dir: PathBuf) -> Result<Self> {
        std::fs::create_dir_all(&data_dir)?;
        let db_path = data_dir.join("babelfloat.db");
        let store = Arc::new(SessionStore::open(&db_path)?);
        let (event_tx, event_rx) = bounded::<SubtitleEvent>(512);
        Ok(Self {
            data_dir,
            store,
            event_tx,
            event_rx,
            active: Mutex::new(None),
            cached_translator: Mutex::new(None),
        })
    }

    fn get_or_load_translator(&self, model_path: &std::path::Path) -> Arc<dyn babel_core::Translator> {
        let mut guard = self.cached_translator.lock();
        if let Some((ref p, ref tr)) = *guard {
            if p == model_path {
                return Arc::clone(tr);
            }
        }
        let tr = build_translator(model_path);
        *guard = Some((model_path.to_path_buf(), Arc::clone(&tr)));
        tr
    }

    pub fn list_microphones(&self) -> Result<Vec<AudioDeviceInfo>> {
        list_input_devices()
    }

    pub fn start_session(&self, mut config: PipelineConfig) -> Result<SessionInfo> {
        self.stop_session()?;

        if config.data_dir.as_os_str().is_empty() {
            config.data_dir = self.data_dir.clone();
        }

        let session_id = Uuid::new_v4().to_string();
        let now = Utc::now();
        let title = format!("实时字幕 {}", now.format("%Y-%m-%d %H:%M"));

        let (recorder, audio_path): (
            Option<Arc<dyn babel_core::AudioRecorderSink>>,
            Option<String>,
        ) = if config.record_audio {
            let wav_path = config
                .data_dir
                .join("recordings")
                .join(format!("{session_id}.wav"));
            let rec = WavSessionRecorder::start(&wav_path)?;
            let path_str = rec.path().to_string_lossy().into_owned();
            (Some(Arc::new(rec)), Some(path_str))
        } else {
            (None, None)
        };

        let session = SessionInfo {
            id: session_id.clone(),
            title,
            created_at: now,
            duration_ms: 0,
            audio_path: audio_path.clone(),
            target_lang: config.target_lang.clone(),
            capture_mode: config.capture_mode,
        };
        self.store.create_session(&session)?;

        // Independent neural Silero VAD v5 instances per source (isolated LSTM states!).
        let vad_system = build_vad_engine(&config.models.vad_model);
        let vad_mic = build_vad_engine(&config.models.vad_model);

        let initial_prompt = babel_core::build_whisper_initial_prompt(
            &config.hotword_presets,
            &config.custom_hotwords,
            &config.source_lang,
        );
        let use_sensevoice_only = config.asr_engine.eq_ignore_ascii_case("sensevoice");
        // SenseVoiceSmall only supports {zh, en, ja, ko, yue}. For other explicitly selected
        // source languages (such as Russian `ru`), disable SenseVoice Pass-1 drafts completely
        // so it never hallucinates garbled Japanese/Chinese drafts over Russian audio!
        let sensevoice_supports_source = {
            let sl = config.source_lang.trim();
            sl.is_empty()
                || sl.eq_ignore_ascii_case("auto")
                || sl.eq_ignore_ascii_case("zh")
                || sl.eq_ignore_ascii_case("en")
                || sl.eq_ignore_ascii_case("ja")
                || sl.eq_ignore_ascii_case("ko")
                || sl.eq_ignore_ascii_case("yue")
        };
        let (draft_asr, final_asr) = if config.cloud.is_asr_active() {
            // Cloud ASR mode:
            // Keep ultra-fast local SenseVoice CPU (~40ms) for instant Pass-1 drafts on its own
            // dedicated thread (when source language is supported by SenseVoice), and build an
            // INDEPENDENT local Pass-2 fallback (preferring local Whisper Metal when installed,
            // never sharing Pass-1's Mutex!) so cloud timeouts NEVER block audio ingestion!
            let local_draft = if sensevoice_supports_source {
                build_draft_asr_engine(
                    &config.models.asr_model,
                    &config.models.asr_tokens,
                    &config.source_lang,
                    4,
                )
            } else {
                None
            };
            let fallback = if config.cloud.fallback_to_local {
                let whisper_choice = if use_sensevoice_only {
                    None
                } else {
                    config.models.whisper_model.as_deref()
                };
                Some(build_asr_engine(
                    whisper_choice,
                    &config.models.asr_model,
                    &config.models.asr_tokens,
                    &config.source_lang,
                    &initial_prompt,
                    4,
                ))
            } else {
                None
            };
            let cloud_asr = build_cloud_asr_engine(
                &config.cloud,
                &config.source_lang,
                &initial_prompt,
                fallback,
            );
            (local_draft, cloud_asr)
        } else {
            let whisper_choice = if use_sensevoice_only {
                None
            } else {
                config.models.whisper_model.as_deref()
            };
            let local_final = build_asr_engine(
                whisper_choice,
                &config.models.asr_model,
                &config.models.asr_tokens,
                &config.source_lang,
                &initial_prompt,
                4,
            );
            let local_draft = if use_sensevoice_only {
                Some(Arc::clone(&local_final))
            } else if sensevoice_supports_source {
                build_draft_asr_engine(
                    &config.models.asr_model,
                    &config.models.asr_tokens,
                    &config.source_lang,
                    4,
                )
            } else {
                None
            };
            (local_draft, local_final)
        };

        let translator = if config.cloud.is_mt_active() {
            build_cloud_translator(&config.cloud, Some(&config.models.mt_model))
        } else {
            self.get_or_load_translator(&config.models.mt_model)
        };
        translator.set_hotword_presets(&config.hotword_presets);

        info!(
            "[SESSION_START] sid={} provider={} cloud_asr={} asr_model={} cloud_mt={} mt_model={} local_asr={} src={} tgt={} silence_ms={} max_seg_ms={} draft_ms={} aec={}",
            session_id,
            if config.cloud.enabled { config.cloud.provider.as_str() } else { "local" },
            config.cloud.is_asr_active(),
            if config.cloud.is_asr_active() { config.cloud.asr_model.as_str() } else { "-" },
            config.cloud.is_mt_active(),
            if config.cloud.is_mt_active() { config.cloud.mt_model.as_str() } else { "-" },
            config.asr_engine,
            config.source_lang,
            config.target_lang,
            config.endpoint_silence_ms,
            config.max_segment_ms,
            config.draft_interval_ms,
            config.enable_aec,
        );

        let handle = BabelPipeline::start_two_pass(
            session_id.clone(),
            config.clone(),
            vad_system,
            vad_mic,
            draft_asr,
            final_asr,
            translator,
            recorder,
            Some(self.store.clone()),
            self.event_tx.clone(),
        );
        let pipeline = Arc::new(Mutex::new(Some(handle)));

        // Launch desktop audio capture (mic + WASAPI loopback on Windows) on a dedicated owner thread.
        let (stop_tx, stop_rx) = bounded::<()>(1);
        let cap_mode = config.capture_mode;
        let selected_mic = config.selected_mic_id.clone();
        let pipe_for_audio = Arc::clone(&pipeline);
        let ev_tx = self.event_tx.clone();
        std::thread::Builder::new()
            .name("babel-audio-owner".to_string())
            .spawn(move || {
                let cb = Arc::new(move |source: AudioSourceKind, samples: Vec<f32>| {
                    if let Some(p) = pipe_for_audio.lock().as_ref() {
                        p.push_audio(source, samples);
                    }
                });
                match AudioCaptureSession::start(cap_mode, selected_mic.as_deref(), cb) {
                    Ok(session_cap) => {
                        let _ = stop_rx.recv();
                        session_cap.stop();
                    }
                    Err(e) => {
                        error!("AudioCaptureSession failed: {e}");
                        let _ = ev_tx.try_send(SubtitleEvent::Error(format!(
                            "音频采集启动失败: {e}"
                        )));
                    }
                }
            })
            .context("failed to spawn audio owner thread")?;

        let _ = self
            .event_tx
            .try_send(SubtitleEvent::SessionStarted(session.clone()));

        *self.active.lock() = Some(ActiveRun {
            session_id,
            pipeline,
            audio_path,
            capture_stop_tx: Some(stop_tx),
        });
        Ok(session)
    }

    pub fn push_external_audio(&self, source: AudioSourceKind, samples_16k: Vec<f32>) {
        if let Some(run) = self.active.lock().as_ref() {
            if let Some(pipe) = run.pipeline.lock().as_ref() {
                pipe.push_audio(source, samples_16k);
            }
        }
    }

    pub fn set_paused(&self, paused: bool) {
        if let Some(run) = self.active.lock().as_ref() {
            if let Some(pipe) = run.pipeline.lock().as_ref() {
                pipe.set_paused(paused);
            }
        }
    }

    pub fn set_target_lang(&self, lang: String) {
        if let Some(run) = self.active.lock().as_ref() {
            if let Some(pipe) = run.pipeline.lock().as_ref() {
                pipe.set_target_lang(lang);
            }
        }
    }

    pub fn stop_session(&self) -> Result<()> {
        let maybe_run = self.active.lock().take();
        if let Some(run) = maybe_run {
            if let Some(tx) = run.capture_stop_tx {
                let _ = tx.send(());
            }
            let duration_ms = if let Some(handle) = run.pipeline.lock().take() {
                handle.stop()
            } else {
                0
            };
            self.store
                .finish_session(&run.session_id, duration_ms, run.audio_path.as_deref())?;
            info!("Stopped session {} ({} ms)", run.session_id, duration_ms);
        }
        Ok(())
    }

    pub fn poll_event(&self) -> Option<SubtitleEvent> {
        self.event_rx.try_recv().ok()
    }

    pub fn list_sessions(&self) -> Result<Vec<SessionInfo>> {
        self.store.list_sessions()
    }

    pub fn search_sessions(&self, query: &str) -> Result<Vec<SessionInfo>> {
        self.store.search_sessions(query)
    }

    pub fn get_session_segments(&self, session_id: &str) -> Result<Vec<SubtitleSegment>> {
        self.store.get_session_segments(session_id)
    }

    pub fn delete_session(&self, session_id: &str) -> Result<()> {
        self.store.delete_session(session_id)
    }

    fn resolve_translator_for_task(
        &self,
        cloud: Option<&CloudConfig>,
        mt_model_path: Option<&std::path::Path>,
    ) -> Option<Arc<dyn babel_core::Translator>> {
        if let Some(c) = cloud {
            if c.is_mt_active() {
                return Some(build_cloud_translator(c, mt_model_path));
            }
        }
        if let Some(p) = mt_model_path {
            Some(self.get_or_load_translator(p))
        } else {
            self.cached_translator
                .lock()
                .as_ref()
                .map(|(_, tr)| Arc::clone(tr))
        }
    }

    /// Manually edit a segment's original and/or translated text, optionally re-translating
    /// from the updated original text using SiliconFlow cloud or local MT with ±2 context.
    #[allow(clippy::too_many_arguments)]
    pub fn revise_segment(
        &self,
        session_id: &str,
        segment_id: u64,
        new_source_text: Option<&str>,
        new_translated_text: Option<&str>,
        retranslate: bool,
        target_lang_override: Option<&str>,
        mt_model_path: Option<&std::path::Path>,
        cloud: Option<&CloudConfig>,
    ) -> Result<SubtitleSegment> {
        let all = self.store.get_session_segments(session_id)?;
        let pos = all
            .iter()
            .position(|s| s.id == segment_id)
            .ok_or_else(|| anyhow::anyhow!("Segment {segment_id} not found in {session_id}"))?;
        let existing = &all[pos];

        let effective_source = new_source_text
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(&existing.source_text);

        let mut computed_translation: Option<String> = None;
        if retranslate && !effective_source.is_empty() {
            if let Some(tr) = self.resolve_translator_for_task(cloud, mt_model_path) {
                // Gather ±2 surrounding sentences (#N-2, #N-1 before; #N+1, #N+2 after)
                // from SQLite for full bidirectional semantic lookback re-translation!
                let before_start = pos.saturating_sub(2);
                let before = (before_start..pos)
                    .map(|i| all[i].source_text.clone())
                    .collect();
                let after_end = (pos + 3).min(all.len());
                let after = ((pos + 1)..after_end)
                    .map(|i| all[i].source_text.clone())
                    .collect();
                let lookback = LookbackTranslationContext { before, after };
                let tgt = target_lang_override
                    .filter(|s| !s.trim().is_empty())
                    .unwrap_or(&existing.target_lang);
                let updated_tr = tr.refine_translation_with_context(
                    effective_source,
                    &existing.detected_lang,
                    tgt,
                    &lookback,
                )?;
                let clean = updated_tr.trim();
                if !clean.is_empty() {
                    computed_translation = Some(clean.to_string());
                }
            }
        }

        let is_pure_ai_lookback =
            new_source_text.is_none() && new_translated_text.is_none() && retranslate;
        let seg = if is_pure_ai_lookback {
            let mut updated = existing.clone();
            if let Some(ref clean) = computed_translation {
                if semantic_text_changed(&updated.translated_text, clean) {
                    if !updated.translated_text.is_empty() {
                        updated.prev_translated_text = Some(updated.translated_text.clone());
                    }
                    updated.translated_text = clean.clone();
                    updated.revision_count = updated.revision_count.saturating_add(1);
                    updated.revision_kind = RevisionKind::AutoLookback;
                    self.store.upsert_segment_inner(&updated)?;
                }
            }
            updated
        } else {
            let final_translated = computed_translation.as_deref().or(new_translated_text);
            self.store.manually_revise_segment(
                session_id,
                segment_id,
                new_source_text,
                final_translated,
            )?
        };

        let _ = self
            .event_tx
            .try_send(SubtitleEvent::SegmentUpdated(seg.clone()));
        Ok(seg)
    }

    /// Retroactively refines translations across an entire session using a ±2 sentence
    /// bidirectional sliding context window (`#N-2, #N-1` before + `#N+1, #N+2` after)
    /// to resolve polysemy, pronouns, and split-clause semantic errors.
    /// Returns `(updated_segments, revised_count)`.
    pub fn refine_session_translations(
        &self,
        session_id: &str,
        target_lang_override: Option<&str>,
        mt_model_path: Option<&std::path::Path>,
        cloud: Option<&CloudConfig>,
    ) -> Result<(Vec<SubtitleSegment>, usize)> {
        let translator = self
            .resolve_translator_for_task(cloud, mt_model_path)
            .ok_or_else(|| anyhow::anyhow!("translator model not configured"))?;

        let mut all = self.store.get_session_segments(session_id)?;
        let snapshot: Vec<String> = all.iter().map(|s| s.source_text.clone()).collect();
        let mut revised_count = 0usize;

        for pos in 0..all.len() {
            let seg = &mut all[pos];
            // Skip manually locked rows or untranslated same-language rows
            if seg.revision_kind == RevisionKind::Manual
                || seg.translated_text.trim().is_empty()
                || seg.source_text.trim().is_empty()
            {
                continue;
            }
            let before_start = pos.saturating_sub(2);
            let before: Vec<String> = snapshot[before_start..pos].to_vec();
            let after_end = (pos + 3).min(snapshot.len());
            let after: Vec<String> = snapshot[(pos + 1)..after_end].to_vec();
            if before.is_empty() && after.is_empty() {
                continue;
            }
            let lookback = LookbackTranslationContext { before, after };
            let tgt = target_lang_override
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(&seg.target_lang);

            if let Ok(refined) = translator.refine_translation_with_context(
                &seg.source_text,
                &seg.detected_lang,
                tgt,
                &lookback,
            ) {
                let clean = refined.trim();
                let len_ok =
                    clean.chars().count() <= seg.translated_text.chars().count().saturating_mul(2) + 24;
                if !clean.is_empty()
                    && len_ok
                    && semantic_text_changed(&seg.translated_text, clean)
                {
                    if seg.prev_translated_text.is_none() {
                        seg.prev_translated_text = Some(seg.translated_text.clone());
                    }
                    seg.translated_text = clean.to_string();
                    seg.revision_count = seg.revision_count.saturating_add(1);
                    seg.revision_kind = RevisionKind::AutoLookback;
                    self.store.upsert_segment_inner(seg)?;
                    let _ = self
                        .event_tx
                        .try_send(SubtitleEvent::SegmentUpdated(seg.clone()));
                    revised_count += 1;
                }
            }
        }
        Ok((all, revised_count))
    }

    pub fn export_subtitles(
        &self,
        session_id: &str,
        format: ExportSubtitleFormat,
        track: ExportSubtitleTrack,
        include_source_tag: bool,
        dst_path: &str,
    ) -> Result<()> {
        let segs = self.store.get_session_segments(session_id)?;
        SubtitleExporter::export_to_file(&segs, format, track, include_source_tag, dst_path)
    }

    pub fn export_recording(&self, session_id: &str, dst_path: &str) -> Result<String> {
        let sessions = self.store.list_sessions()?;
        let session = sessions
            .into_iter()
            .find(|s| s.id == session_id)
            .ok_or_else(|| anyhow::anyhow!("Session not found: {session_id}"))?;
        let src = session
            .audio_path
            .ok_or_else(|| anyhow::anyhow!("Session {session_id} has no recorded audio"))?;
        let out = WavSessionRecorder::export_wav(src, dst_path)?;
        Ok(out.to_string_lossy().into_owned())
    }
}

// ============================================================================
// C-ABI Exports for Flutter (dart:ffi) & Android JNI
// ============================================================================

static ENGINE: OnceLock<Mutex<Option<Arc<BabelController>>>> = OnceLock::new();

fn engine_slot() -> &'static Mutex<Option<Arc<BabelController>>> {
    ENGINE.get_or_init(|| Mutex::new(None))
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s).unwrap_or_else(|_| CString::new("").unwrap()).into_raw()
}

fn json_ok<T: serde::Serialize>(val: T) -> *mut c_char {
    let payload = serde_json::json!({ "ok": true, "data": val });
    to_c_string(payload.to_string())
}

fn json_err(err: impl std::fmt::Display) -> *mut c_char {
    let payload = serde_json::json!({ "ok": false, "error": err.to_string() });
    to_c_string(payload.to_string())
}

unsafe fn from_c_str(ptr: *const c_char) -> Result<String> {
    if ptr.is_null() {
        anyhow::bail!("null C string pointer");
    }
    Ok(CStr::from_ptr(ptr).to_string_lossy().into_owned())
}

#[no_mangle]
pub extern "C" fn babel_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn babel_init(data_dir_utf8: *const c_char) -> *mut c_char {
    let dir = match unsafe { from_c_str(data_dir_utf8) } {
        Ok(d) => PathBuf::from(d),
        Err(e) => return json_err(e),
    };
    init_file_logging(&dir);
    match BabelController::new(dir) {
        Ok(ctrl) => {
            *engine_slot().lock() = Some(Arc::new(ctrl));
            json_ok("initialized")
        }
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_list_mics_json() -> *mut c_char {
    match list_input_devices() {
        Ok(list) => json_ok(list),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_start_session_json(config_json_utf8: *const c_char) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let raw = match unsafe { from_c_str(config_json_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    let cfg: PipelineConfig = match serde_json::from_str(&raw) {
        Ok(c) => c,
        Err(e) => return json_err(format!("invalid config json: {e}")),
    };
    match ctrl.start_session(cfg) {
        Ok(session) => json_ok(session),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_stop_session() -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    match ctrl.stop_session() {
        Ok(()) => json_ok("stopped"),
        Err(e) => json_err(e),
    }
}

/// Push external 16 kHz mono f32 audio (e.g. from macOS ScreenCaptureKit or Android AudioPlaybackCapture).
/// `source_kind`: 0 = System, 1 = Microphone.
#[no_mangle]
pub extern "C" fn babel_push_external_audio(
    source_kind: i32,
    samples_ptr: *const f32,
    sample_count: usize,
) {
    if samples_ptr.is_null() || sample_count == 0 {
        return;
    }
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return,
    };
    let source = if source_kind == 0 {
        AudioSourceKind::System
    } else {
        AudioSourceKind::Microphone
    };
    let slice = unsafe { std::slice::from_raw_parts(samples_ptr, sample_count) };
    ctrl.push_external_audio(source, slice.to_vec());
}

#[no_mangle]
pub extern "C" fn babel_poll_event_json() -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return std::ptr::null_mut(),
    };
    match ctrl.poll_event() {
        Some(ev) => json_ok(ev),
        None => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn babel_set_paused(paused: bool) {
    if let Some(ctrl) = engine_slot().lock().clone() {
        ctrl.set_paused(paused);
    }
}

#[no_mangle]
pub extern "C" fn babel_set_target_lang(lang_utf8: *const c_char) {
    if let (Some(ctrl), Ok(lang)) = (engine_slot().lock().clone(), unsafe { from_c_str(lang_utf8) }) {
        ctrl.set_target_lang(lang);
    }
}

#[no_mangle]
pub extern "C" fn babel_list_sessions_json() -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    match ctrl.list_sessions() {
        Ok(list) => json_ok(list),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_search_sessions_json(query_utf8: *const c_char) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let query = unsafe { from_c_str(query_utf8) }.unwrap_or_default();
    match ctrl.search_sessions(&query) {
        Ok(list) => json_ok(list),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_get_segments_json(session_id_utf8: *const c_char) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let sid = match unsafe { from_c_str(session_id_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    match ctrl.get_session_segments(&sid) {
        Ok(segs) => json_ok(segs),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_delete_session_json(session_id_utf8: *const c_char) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let sid = match unsafe { from_c_str(session_id_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    match ctrl.delete_session(&sid) {
        Ok(()) => json_ok("deleted"),
        Err(e) => json_err(e),
    }
}

#[derive(serde::Deserialize)]
struct ReviseSegmentReq {
    session_id: String,
    segment_id: u64,
    source_text: Option<String>,
    translated_text: Option<String>,
    #[serde(default)]
    retranslate: bool,
    target_lang: Option<String>,
    mt_model_path: Option<String>,
    #[serde(default)]
    cloud: Option<CloudConfig>,
}

#[no_mangle]
pub extern "C" fn babel_revise_segment_json(req_json_utf8: *const c_char) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let raw = match unsafe { from_c_str(req_json_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    let req: ReviseSegmentReq = match serde_json::from_str(&raw) {
        Ok(r) => r,
        Err(e) => return json_err(format!("invalid revise request: {e}")),
    };
    let mt_path = req.mt_model_path.as_deref().map(std::path::Path::new);
    match ctrl.revise_segment(
        &req.session_id,
        req.segment_id,
        req.source_text.as_deref(),
        req.translated_text.as_deref(),
        req.retranslate,
        req.target_lang.as_deref(),
        mt_path,
        req.cloud.as_ref(),
    ) {
        Ok(seg) => json_ok(seg),
        Err(e) => json_err(e),
    }
}

#[derive(serde::Deserialize)]
struct RefineSessionTranslationsReq {
    session_id: String,
    target_lang: Option<String>,
    mt_model_path: Option<String>,
    #[serde(default)]
    cloud: Option<CloudConfig>,
}

#[no_mangle]
pub extern "C" fn babel_refine_session_translations_json(
    req_json_utf8: *const c_char,
) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let raw = match unsafe { from_c_str(req_json_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    let req: RefineSessionTranslationsReq = match serde_json::from_str(&raw) {
        Ok(r) => r,
        Err(e) => return json_err(format!("invalid refine session request: {e}")),
    };
    let mt_path = req.mt_model_path.as_deref().map(std::path::Path::new);
    match ctrl.refine_session_translations(
        &req.session_id,
        req.target_lang.as_deref(),
        mt_path,
        req.cloud.as_ref(),
    ) {
        Ok((segments, revised_count)) => json_ok(serde_json::json!({
            "segments": segments,
            "revised_count": revised_count,
        })),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_test_cloud_json(cloud_json_utf8: *const c_char) -> *mut c_char {
    let raw = match unsafe { from_c_str(cloud_json_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    let cloud: CloudConfig = match serde_json::from_str(&raw) {
        Ok(c) => c,
        Err(e) => return json_err(format!("invalid cloud config: {e}")),
    };
    match test_siliconflow_connection(&cloud) {
        Ok((latency_ms, sample_output)) => json_ok(serde_json::json!({
            "latency_ms": latency_ms,
            "sample_output": sample_output,
            "model": cloud.mt_model,
        })),
        Err(e) => json_err(e),
    }
}

fn semantic_text_changed(old: &str, new: &str) -> bool {
    let norm = |s: &str| -> String {
        s.chars()
            .filter(|c| c.is_alphanumeric())
            .flat_map(|c| c.to_lowercase())
            .collect()
    };
    let a = norm(old);
    let b = norm(new);
    !a.is_empty() && !b.is_empty() && a != b
}

#[derive(serde::Deserialize)]
struct ExportSubtitlesReq {
    session_id: String,
    format: ExportSubtitleFormat,
    track: ExportSubtitleTrack,
    include_source_tag: bool,
    dst_path: String,
}

#[no_mangle]
pub extern "C" fn babel_export_subtitles_json(req_json_utf8: *const c_char) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let raw = match unsafe { from_c_str(req_json_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    let req: ExportSubtitlesReq = match serde_json::from_str(&raw) {
        Ok(r) => r,
        Err(e) => return json_err(format!("invalid export request: {e}")),
    };
    match ctrl.export_subtitles(
        &req.session_id,
        req.format,
        req.track,
        req.include_source_tag,
        &req.dst_path,
    ) {
        Ok(()) => json_ok(req.dst_path),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_export_recording_json(
    session_id_utf8: *const c_char,
    dst_path_utf8: *const c_char,
) -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let sid = match unsafe { from_c_str(session_id_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    let dst = match unsafe { from_c_str(dst_path_utf8) } {
        Ok(s) => s,
        Err(e) => return json_err(e),
    };
    match ctrl.export_recording(&sid, &dst) {
        Ok(out) => json_ok(out),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn babel_list_hotword_presets_json() -> *mut c_char {
    json_ok(babel_core::PRESET_HOTWORDS)
}

#[no_mangle]
pub extern "C" fn babel_get_log_path_json() -> *mut c_char {
    let ctrl = match engine_slot().lock().clone() {
        Some(c) => c,
        None => return json_err("engine not initialized"),
    };
    let log_path = ctrl.data_dir.join("logs").join("babelfloat.log");
    json_ok(log_path.to_string_lossy().into_owned())
}

/// Android JNI bridge allowing Kotlin's foreground `SubtitleOverlayService`
/// (`AudioPlaybackCapture` + `AudioRecord`) to push 16 kHz mono f32 PCM straight
/// into the Rust pipeline with zero Dart round-trip overhead, even when backgrounded.
#[cfg(target_os = "android")]
#[no_mangle]
pub extern "system" fn Java_com_babelfloat_babelfloat_NativeAudioBridge_nativePushAudio(
    env: jni::JNIEnv,
    _class: jni::objects::JClass,
    source_kind: jni::sys::jint,
    pcm: jni::objects::JFloatArray,
    len: jni::sys::jint,
) {
    if len <= 0 {
        return;
    }
    let count = len as usize;
    let mut buf = vec![0.0f32; count];
    if env.get_float_array_region(&pcm, 0, &mut buf).is_err() {
        return;
    }
    if let Some(ctrl) = engine_slot().lock().clone() {
        let source = if source_kind == 0 {
            AudioSourceKind::System
        } else {
            AudioSourceKind::Microphone
        };
        ctrl.push_external_audio(source, buf);
    }
}
