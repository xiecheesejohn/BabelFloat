use crate::aec::EchoGuard;
use crate::clock::SampleClock;
use crate::traits::{
    AsrRecognizer, AudioRecorderSink, LookbackTranslationContext, SegmentPersister, Translator,
    VadDetector,
};
use crate::types::{
    AudioChunk, AudioSourceKind, EngineState, PipelineConfig, RevisionKind, SubtitleEvent,
    SubtitleSegment, SubtitleStatus, TARGET_SAMPLE_RATE,
};
use crossbeam_channel::{Receiver, Sender, TrySendError};
use parking_lot::{Condvar, Mutex, RwLock};
use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};
use tracing::{error, info, warn};

/// Pre-roll ring buffer (250 ms) so the initial consonant of an utterance is never clipped.
const PREROLL_SAMPLES: usize = (TARGET_SAMPLE_RATE as usize) / 4; // 4,000 samples = 250 ms
/// Overlap carried into the next segment on forced max-duration splits so mid-word cuts heal
/// without duplicating whole words or digits across consecutive chunks.
const FORCED_SPLIT_OVERLAP_SAMPLES: usize = (TARGET_SAMPLE_RATE as usize) * 12 / 100; // 120 ms

/// Per-source VAD + speech accumulation buffer so System audio and Microphone
/// speech are tracked independently without garbling each other.
struct SourceStreamState {
    in_speech: bool,
    segment_id: u64,
    start_sample: u64,
    last_voice_sample: u64,
    last_draft_sample: u64,
    /// Trailing 250 ms ring buffer captured while idle to preserve utterance onset.
    preroll: VecDeque<f32>,
    buffer: Vec<f32>,
}

impl SourceStreamState {
    fn new() -> Self {
        Self {
            in_speech: false,
            segment_id: 0,
            start_sample: 0,
            last_voice_sample: 0,
            last_draft_sample: 0,
            preroll: VecDeque::with_capacity(PREROLL_SAMPLES + 2048),
            buffer: Vec::with_capacity(TARGET_SAMPLE_RATE as usize * 8),
        }
    }

    fn push_preroll(&mut self, samples: &[f32]) {
        for &s in samples {
            if self.preroll.len() >= PREROLL_SAMPLES {
                self.preroll.pop_front();
            }
            self.preroll.push_back(s);
        }
    }

    fn reset(&mut self) {
        self.in_speech = false;
        self.segment_id = 0;
        self.start_sample = 0;
        self.last_voice_sample = 0;
        self.last_draft_sample = 0;
        self.buffer.clear();
    }
}

/// Completed clause dispatched from Thread 1 (Silero VAD + Fast Pass-1 Draft)
/// to Thread 2 (High-Accuracy Pass-2 Contextual Whisper ASR).
struct RefineJob {
    segment_id: u64,
    source: AudioSourceKind,
    start_ms: u64,
    end_ms: u64,
    samples_16k: Vec<f32>,
    /// Fallback text from Pass-1 Draft in case Pass-2 produces empty output.
    draft_fallback: Option<(String, String)>,
    /// True when `draft_fallback` was transcribed on the full committed audio buffer
    /// (so comparing Pass-1 vs Pass-2 represents a true full-clause retroactive correction).
    draft_is_full_clause: bool,
    /// True when this chunk was force-split mid-utterance at `max_segment_ms` rather than
    /// ending at a natural speaker pause (used to strip premature mid-sentence periods).
    was_forced_split: bool,
    /// Wall-clock timestamp when VAD committed this clause (for true end-to-end latency telemetry).
    committed_at: Instant,
}

#[derive(Clone, Default)]
struct LiveDraftTranslation {
    source_text: String,
    target_lang: String,
    translated_text: String,
    is_complete: bool,
}

struct TranslationJob {
    segment: SubtitleSegment,
    context: Vec<String>,
    /// Existing live draft translation carried over so Final MT never flashes blank,
    /// and can commit in 0 ms when Draft MT already completed the exact same text!
    carried_draft: LiveDraftTranslation,
    committed_at: Instant,
    queued_at: Instant,
}

#[derive(Default)]
struct SessionMetrics {
    vad_commits: AtomicU64,
    forced_splits: AtomicU64,
    asr_count: AtomicU64,
    asr_total_ms: AtomicU64,
    draft_mt_ok: AtomicU64,
    draft_mt_skipped_busy: AtomicU64,
    draft_mt_err: AtomicU64,
    final_mt_reused_0ms: AtomicU64,
    final_mt_streamed: AtomicU64,
    final_mt_err: AtomicU64,
    final_mt_ttft_sum_ms: AtomicU64,
    final_mt_total_sum_ms: AtomicU64,
    e2e_sum_ms: AtomicU64,
    e2e_max_ms: AtomicU64,
    lookback_applied: AtomicU64,
}

impl SessionMetrics {
    fn record_max(slot: &AtomicU64, val: u64) {
        let mut cur = slot.load(Ordering::Relaxed);
        while val > cur {
            match slot.compare_exchange_weak(cur, val, Ordering::Relaxed, Ordering::Relaxed) {
                Ok(_) => break,
                Err(next) => cur = next,
            }
        }
    }

    fn log_summary(&self, session_id: &str, duration_ms: u64) {
        let commits = self.vad_commits.load(Ordering::Relaxed);
        let forced = self.forced_splits.load(Ordering::Relaxed);
        let asr_n = self.asr_count.load(Ordering::Relaxed);
        let asr_avg = self.asr_total_ms.load(Ordering::Relaxed).checked_div(asr_n).unwrap_or(0);
        let reused = self.final_mt_reused_0ms.load(Ordering::Relaxed);
        let streamed = self.final_mt_streamed.load(Ordering::Relaxed);
        let mt_done = reused + streamed;
        let mt_ttft_avg = self.final_mt_ttft_sum_ms.load(Ordering::Relaxed).checked_div(streamed).unwrap_or(0);
        let mt_total_avg = self.final_mt_total_sum_ms.load(Ordering::Relaxed).checked_div(streamed).unwrap_or(0);
        let e2e_avg = self.e2e_sum_ms.load(Ordering::Relaxed).checked_div(mt_done).unwrap_or(0);
        let e2e_max = self.e2e_max_ms.load(Ordering::Relaxed);
        info!(
            "[SESSION_SUMMARY] sid={} dur_s={:.1} commits={} forced_splits={} asr_avg_ms={} draft_mt_ok={} draft_mt_yield={} draft_mt_err={} final_mt_reused_0ms={} final_mt_streamed={} final_mt_err={} mt_ttft_avg_ms={} mt_total_avg_ms={} e2e_avg_ms={} e2e_max_ms={} lookback_applied={}",
            session_id,
            duration_ms as f64 / 1000.0,
            commits,
            forced,
            asr_avg,
            self.draft_mt_ok.load(Ordering::Relaxed),
            self.draft_mt_skipped_busy.load(Ordering::Relaxed),
            self.draft_mt_err.load(Ordering::Relaxed),
            reused,
            streamed,
            self.final_mt_err.load(Ordering::Relaxed),
            mt_ttft_avg,
            mt_total_avg,
            e2e_avg,
            e2e_max,
            self.lookback_applied.load(Ordering::Relaxed),
        );
    }
}

/// Real-time Draft ASR snapshot dispatched to Thread 5 (`babel-draft-mt-worker`)
/// so the floating subtitle window streams live translation while the speaker is still talking!
struct DraftMtJob {
    session_id: String,
    segment_id: u64,
    source: AudioSourceKind,
    start_ms: u64,
    end_ms: u64,
    detected_lang: String,
    target_lang: String,
    source_text: String,
    context: Vec<String>,
    created_at: Instant,
}

/// 1-slot "latest-only" mailbox for simultaneous live draft translation.
/// Never blocks Thread 1 (VAD/Draft ASR) and never accumulates stale backlog —
/// newer ASR words overwrite any unstarted draft immediately.
struct LatestDraftMailbox {
    state: Mutex<(Option<DraftMtJob>, bool)>, // (latest_job, closed)
    cv: Condvar,
}

impl LatestDraftMailbox {
    fn new() -> Self {
        Self {
            state: Mutex::new((None, false)),
            cv: Condvar::new(),
        }
    }

    fn push(&self, job: DraftMtJob) {
        let mut guard = self.state.lock();
        if guard.1 {
            return;
        }
        guard.0 = Some(job);
        self.cv.notify_one();
    }

    fn take_blocking(&self) -> Option<DraftMtJob> {
        let mut guard = self.state.lock();
        loop {
            if let Some(job) = guard.0.take() {
                return Some(job);
            }
            if guard.1 {
                return None;
            }
            self.cv.wait(&mut guard);
        }
    }

    fn close(&self) {
        let mut guard = self.state.lock();
        guard.1 = true;
        guard.0 = None;
        self.cv.notify_all();
    }
}

pub struct PipelineHandle {
    audio_tx: Sender<AudioChunk>,
    stop_flag: Arc<AtomicBool>,
    paused_flag: Arc<AtomicBool>,
    target_lang: Arc<RwLock<String>>,
    clock: Arc<SampleClock>,
    /// Per-source contiguous sample cursors to eliminate OS callback jitter gaps/overwrites.
    sys_cursor: AtomicU64,
    mic_cursor: AtomicU64,
    aec: Arc<EchoGuard>,
    draft_mt_mailbox: Arc<LatestDraftMailbox>,
    metrics: Arc<SessionMetrics>,
    is_cloud_session: bool,
    vad_thread: Option<JoinHandle<()>>,
    refine_thread: Option<JoinHandle<()>>,
    mt_threads: Vec<JoinHandle<()>>,
    draft_mt_thread: Option<JoinHandle<()>>,
    lookback_thread: Option<JoinHandle<()>>,
    recorder: Option<Arc<dyn AudioRecorderSink>>,
    event_tx: Sender<SubtitleEvent>,
    session_id: String,
}

impl PipelineHandle {
    pub fn push_audio(&self, source: AudioSourceKind, samples_16k: Vec<f32>) {
        if self.paused_flag.load(Ordering::Relaxed)
            || self.stop_flag.load(Ordering::Relaxed)
            || samples_16k.is_empty()
        {
            return;
        }
        let wall_sample = self.clock.now_sample();
        let cursor = match source {
            AudioSourceKind::System => &self.sys_cursor,
            AudioSourceKind::Microphone => &self.mic_cursor,
        };
        let prev = cursor.load(Ordering::Relaxed);
        // Stay strictly sample-contiguous unless this is the first chunk or a >400ms stream pause.
        let max_drift = SampleClock::ms_to_samples(400);
        let start_sample = if prev == 0 || wall_sample.abs_diff(prev) > max_drift {
            wall_sample
        } else {
            prev
        };
        let end_sample = start_sample + samples_16k.len() as u64;
        cursor.store(end_sample, Ordering::Relaxed);
        self.clock.advance_to(end_sample);

        // TeamSpeak-style acoustic echo suppression:
        // System audio updates the far-end reference envelope; Microphone audio is
        // filtered against far-end speaker bleed before BOTH WAV recording and VAD/ASR.
        let processed = match source {
            AudioSourceKind::System => {
                self.aec.feed_system_reference(end_sample, &samples_16k);
                samples_16k
            }
            AudioSourceKind::Microphone => {
                let (cleaned, _suppressed) = self.aec.filter_mic_chunk(start_sample, &samples_16k);
                cleaned
            }
        };

        if let Some(rec) = &self.recorder {
            rec.push_audio(source, start_sample, &processed);
        }

        let chunk = AudioChunk {
            source,
            samples: processed,
            start_sample,
        };
        if let Err(TrySendError::Full(_)) = self.audio_tx.try_send(chunk) {
            warn!("audio pipeline queue full; dropping chunk to keep realtime latency low");
        }
    }

    pub fn set_paused(&self, paused: bool) {
        self.paused_flag.store(paused, Ordering::SeqCst);
        let _ = self.event_tx.try_send(SubtitleEvent::StateChanged(if paused {
            EngineState::Paused
        } else {
            EngineState::Running
        }));
    }

    pub fn set_target_lang(&self, lang: String) {
        *self.target_lang.write() = lang;
    }

    pub fn duration_ms(&self) -> u64 {
        self.clock.duration_ms()
    }

    pub fn stop(mut self) -> u64 {
        self.stop_flag.store(true, Ordering::SeqCst);
        self.draft_mt_mailbox.close();
        // Drop sender by replacing with a dummy channel so Thread 1 exits immediately.
        let (dummy_tx, _) = crossbeam_channel::bounded(1);
        let _old_tx = std::mem::replace(&mut self.audio_tx, dummy_tx);
        drop(_old_tx);

        // Thread 1 (VAD) exits in a few ms because it checks `stop_flag` on every chunk.
        if let Some(handle) = self.vad_thread.take() {
            let _ = handle.join();
        }
        // Finalize WAV recording immediately once audio ingestion has stopped (never wait for MT/cloud!).
        if let Some(rec) = &self.recorder {
            if let Err(e) = rec.finish() {
                error!("failed to finalize recording: {e}");
            }
        }
        // In local mode, join Pass-2 & MT cleanly; in cloud mode, detach HTTP workers after
        // `stop_flag = true` so an in-flight network request NEVER freezes Stop/Quit!
        if !self.is_cloud_session {
            if let Some(handle) = self.refine_thread.take() {
                let _ = handle.join();
            }
            for handle in self.mt_threads.drain(..) {
                let _ = handle.join();
            }
        } else {
            let _ = self.refine_thread.take();
            self.mt_threads.clear();
        }
        // Detach background simultaneous draft-MT and lookback workers.
        let _ = self.draft_mt_thread.take();
        let _ = self.lookback_thread.take();

        let duration_ms = self.clock.duration_ms();
        self.metrics.log_summary(&self.session_id, duration_ms);
        let _ = self.event_tx.try_send(SubtitleEvent::SessionEnded {
            session_id: self.session_id.clone(),
            duration_ms,
        });
        let _ = self
            .event_tx
            .try_send(SubtitleEvent::StateChanged(EngineState::Stopped));
        duration_ms
    }
}

pub struct BabelPipeline;

impl BabelPipeline {
    /// Industry-standard 3-stage Two-Pass Streaming + Contextual Refinement pipeline:
    ///
    /// - **Stage 1 (`babel-vad-draft-worker`)**: Real-time neural Silero VAD (per source) +
    ///   ultra-fast CPU Pass-1 Draft ASR (SenseVoice, ~40ms) for <0.5s live words on screen.
    /// - **Stage 2 (`babel-refine-worker`)**: High-accuracy Pass-2 Final ASR (Whisper Metal)
    ///   with cross-sentence rolling context prompt, correcting Pass-1 drafts in-place.
    /// - **Stage 3 (`babel-mt-worker`)**: Contextual streaming translation (HY-MT1.5 Metal)
    ///   using official cross-sentence attention prompt.
    #[allow(clippy::too_many_arguments)]
    pub fn start_two_pass(
        session_id: String,
        config: PipelineConfig,
        vad_system: Arc<dyn VadDetector>,
        vad_mic: Arc<dyn VadDetector>,
        draft_asr: Option<Arc<dyn AsrRecognizer>>,
        final_asr: Arc<dyn AsrRecognizer>,
        translator: Arc<dyn Translator>,
        recorder: Option<Arc<dyn AudioRecorderSink>>,
        persister: Option<Arc<dyn SegmentPersister>>,
        event_tx: Sender<SubtitleEvent>,
    ) -> PipelineHandle {
        let (audio_tx, audio_rx) = crossbeam_channel::bounded::<AudioChunk>(256);
        let (refine_tx, refine_rx) = crossbeam_channel::bounded::<RefineJob>(16);
        let (mt_tx, mt_rx) = crossbeam_channel::bounded::<TranslationJob>(32);
        // Bounded 2-slot background lookback channel: keeps bidirectional semantic lookback
        // completely off the live MT critical path and naturally drops stale lookbacks under load.
        let (lookback_tx, lookback_rx) =
            crossbeam_channel::bounded::<(SubtitleSegment, LookbackTranslationContext)>(2);

        let stop_flag = Arc::new(AtomicBool::new(false));
        let paused_flag = Arc::new(AtomicBool::new(false));
        let refine_busy = Arc::new(AtomicBool::new(false));
        let mt_busy = Arc::new(AtomicBool::new(false));
        let mt_pending = Arc::new(AtomicUsize::new(0));
        let is_cloud_asr = config.cloud.is_asr_active();
        let is_cloud_mt = config.cloud.is_mt_active();
        let is_cloud_session = is_cloud_asr || is_cloud_mt;
        let explicit_non_zh = !config.source_lang.is_empty()
            && !config.source_lang.eq_ignore_ascii_case("auto")
            && !config.source_lang.eq_ignore_ascii_case("zh");
        let target_lang = Arc::new(RwLock::new(config.target_lang.clone()));
        let clock = Arc::new(SampleClock::new());
        let aec = Arc::new(EchoGuard::new(
            config.enable_aec
                && config.capture_mode == crate::types::AudioCaptureMode::SystemAndMicrophone,
        ));
        let next_segment_id = Arc::new(AtomicU64::new(1));
        let draft_mt_mailbox = Arc::new(LatestDraftMailbox::new());
        let metrics = Arc::new(SessionMetrics::default());
        let finalized_segments: Arc<RwLock<HashSet<u64>>> = Arc::new(RwLock::new(HashSet::new()));
        let live_draft_translations: Arc<RwLock<HashMap<u64, LiveDraftTranslation>>> =
            Arc::new(RwLock::new(HashMap::new()));
        let shared_recent_context: Arc<RwLock<HashMap<AudioSourceKind, Vec<String>>>> =
            Arc::new(RwLock::new(HashMap::new()));
        let shared_recent_mt: Arc<Mutex<HashMap<AudioSourceKind, VecDeque<SubtitleSegment>>>> =
            Arc::new(Mutex::new(HashMap::new()));

        let _ = event_tx.try_send(SubtitleEvent::StateChanged(EngineState::Running));

        // Thread 5: Real-Time Simultaneous Draft Translation worker (latest-only mailbox).
        // Streams live translation directly into active Draft segments while the speaker is
        // still talking, yielding automatically whenever Final MT has pending backlog!
        let dmt_mailbox = Arc::clone(&draft_mt_mailbox);
        let dmt_stop = Arc::clone(&stop_flag);
        let dmt_refine_busy = Arc::clone(&refine_busy);
        let dmt_mt_busy = Arc::clone(&mt_busy);
        let dmt_mt_pending = Arc::clone(&mt_pending);
        let dmt_metrics = Arc::clone(&metrics);
        let dmt_finalized = Arc::clone(&finalized_segments);
        let dmt_live_tr = Arc::clone(&live_draft_translations);
        let dmt_translator = Arc::clone(&translator);
        let dmt_event_tx = event_tx.clone();
        let draft_mt_thread = thread::Builder::new()
            .name("babel-draft-mt-worker".to_string())
            .spawn(move || {
                Self::run_draft_mt_loop(
                    dmt_mailbox,
                    dmt_stop,
                    dmt_refine_busy,
                    dmt_mt_busy,
                    dmt_mt_pending,
                    dmt_metrics,
                    is_cloud_mt,
                    dmt_finalized,
                    dmt_live_tr,
                    dmt_translator,
                    dmt_event_tx,
                );
            })
            .expect("spawn babel-draft-mt-worker");

        // Thread 4: Non-blocking Background Semantic Lookback worker.
        // Only runs when Final MT has zero backlog so it NEVER steals API quota or GPU time!
        let lb_stop = Arc::clone(&stop_flag);
        let lb_refine_busy = Arc::clone(&refine_busy);
        let lb_mt_busy = Arc::clone(&mt_busy);
        let lb_mt_pending = Arc::clone(&mt_pending);
        let lb_metrics = Arc::clone(&metrics);
        let lb_translator = Arc::clone(&translator);
        let lb_persister = persister.clone();
        let lb_event_tx = event_tx.clone();
        let lookback_thread = thread::Builder::new()
            .name("babel-lookback-worker".to_string())
            .spawn(move || {
                Self::run_lookback_loop(
                    lookback_rx,
                    lb_stop,
                    lb_refine_busy,
                    lb_mt_busy,
                    lb_mt_pending,
                    lb_metrics,
                    is_cloud_mt,
                    lb_translator,
                    lb_persister,
                    lb_event_tx,
                );
            })
            .expect("spawn babel-lookback-worker");

        // Thread 3(a..c): Live Streaming Final Translation workers.
        // In cloud mode, run 3 concurrent HTTP workers so a single 2s cloud tail spike NEVER
        // causes head-of-line blocking or lets ASR run ahead of translation! In local Metal
        // GPU mode, stay single-worker so local GPU never contends.
        let mt_worker_count = if is_cloud_mt { 3 } else { 1 };
        let mut mt_threads = Vec::with_capacity(mt_worker_count);
        for worker_idx in 0..mt_worker_count {
            let w_rx = mt_rx.clone();
            let w_stop = Arc::clone(&stop_flag);
            let w_busy = Arc::clone(&mt_busy);
            let w_pending = Arc::clone(&mt_pending);
            let w_metrics = Arc::clone(&metrics);
            let w_translator = Arc::clone(&translator);
            let w_lookback_tx = lookback_tx.clone();
            let w_persister = persister.clone();
            let w_recent = Arc::clone(&shared_recent_mt);
            let w_event_tx = event_tx.clone();
            let handle = thread::Builder::new()
                .name(format!("babel-mt-worker-{worker_idx}"))
                .spawn(move || {
                    Self::run_mt_loop(
                        worker_idx,
                        w_rx,
                        w_stop,
                        w_busy,
                        w_pending,
                        w_metrics,
                        is_cloud_mt,
                        w_translator,
                        w_lookback_tx,
                        w_persister,
                        w_recent,
                        w_event_tx,
                    );
                })
                .expect("spawn babel-mt-worker");
            mt_threads.push(handle);
        }

        // Thread 2: Pass-2 High-Accuracy Contextual Refinement ASR worker (Whisper Metal / Cloud)
        let refine_stop = Arc::clone(&stop_flag);
        let refine_busy_flag = Arc::clone(&refine_busy);
        let refine_mt_pending = Arc::clone(&mt_pending);
        let refine_metrics = Arc::clone(&metrics);
        let refine_target_lang = Arc::clone(&target_lang);
        let refine_event_tx = event_tx.clone();
        let refine_session_id = session_id.clone();
        let refine_persister = persister;
        let refine_aec = Arc::clone(&aec);
        let refine_finalized = Arc::clone(&finalized_segments);
        let refine_live_tr = Arc::clone(&live_draft_translations);
        let refine_shared_ctx = Arc::clone(&shared_recent_context);
        let refine_thread = thread::Builder::new()
            .name("babel-refine-worker".to_string())
            .spawn(move || {
                Self::run_refine_loop(
                    refine_session_id,
                    refine_rx,
                    refine_stop,
                    refine_busy_flag,
                    refine_mt_pending,
                    refine_metrics,
                    is_cloud_asr,
                    explicit_non_zh,
                    refine_target_lang,
                    final_asr,
                    mt_tx,
                    refine_persister,
                    refine_aec,
                    refine_finalized,
                    refine_live_tr,
                    refine_shared_ctx,
                    refine_event_tx,
                );
            })
            .expect("spawn babel-refine-worker");

        // Thread 1: Non-blocking Silero VAD + Ultra-Fast Pass-1 Draft ASR worker (SenseVoice CPU)
        let vad_stop = Arc::clone(&stop_flag);
        let vad_target_lang = Arc::clone(&target_lang);
        let vad_event_tx = event_tx.clone();
        let vad_session_id = session_id.clone();
        let vad_draft_mt = Arc::clone(&draft_mt_mailbox);
        let vad_mt_pending = Arc::clone(&mt_pending);
        let vad_metrics = Arc::clone(&metrics);
        let vad_live_tr = Arc::clone(&live_draft_translations);
        let vad_shared_ctx = Arc::clone(&shared_recent_context);
        let vad_thread = thread::Builder::new()
            .name("babel-vad-draft-worker".to_string())
            .spawn(move || {
                Self::run_vad_draft_loop(
                    vad_session_id,
                    config,
                    audio_rx,
                    vad_stop,
                    vad_target_lang,
                    next_segment_id,
                    vad_system,
                    vad_mic,
                    draft_asr,
                    refine_tx,
                    vad_draft_mt,
                    vad_mt_pending,
                    vad_metrics,
                    vad_live_tr,
                    vad_shared_ctx,
                    is_cloud_mt,
                    vad_event_tx,
                );
            })
            .expect("spawn babel-vad-draft-worker");

        PipelineHandle {
            audio_tx,
            stop_flag,
            paused_flag,
            target_lang,
            clock,
            sys_cursor: AtomicU64::new(0),
            mic_cursor: AtomicU64::new(0),
            aec,
            draft_mt_mailbox,
            metrics,
            is_cloud_session,
            vad_thread: Some(vad_thread),
            refine_thread: Some(refine_thread),
            mt_threads,
            draft_mt_thread: Some(draft_mt_thread),
            lookback_thread: Some(lookback_thread),
            recorder,
            event_tx,
            session_id,
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn start(
        session_id: String,
        config: PipelineConfig,
        vad: Arc<dyn VadDetector>,
        asr: Arc<dyn AsrRecognizer>,
        translator: Arc<dyn Translator>,
        recorder: Option<Arc<dyn AudioRecorderSink>>,
        persister: Option<Arc<dyn SegmentPersister>>,
        event_tx: Sender<SubtitleEvent>,
    ) -> PipelineHandle {
        Self::start_two_pass(
            session_id,
            config,
            Arc::clone(&vad),
            vad,
            None,
            asr,
            translator,
            recorder,
            persister,
            event_tx,
        )
    }

    /// Thread 1: Real-time audio ingestion, per-source Silero VAD, and ultra-fast Pass-1 Drafts.
    /// Because Pass-2 Whisper runs on Thread 2 and live Draft MT runs on Thread 5, this loop
    /// NEVER stalls waiting for GPU or cloud inference!
    #[allow(clippy::too_many_arguments)]
    fn run_vad_draft_loop(
        session_id: String,
        config: PipelineConfig,
        audio_rx: Receiver<AudioChunk>,
        stop_flag: Arc<AtomicBool>,
        target_lang: Arc<RwLock<String>>,
        next_segment_id: Arc<AtomicU64>,
        vad_system: Arc<dyn VadDetector>,
        vad_mic: Arc<dyn VadDetector>,
        draft_asr: Option<Arc<dyn AsrRecognizer>>,
        refine_tx: Sender<RefineJob>,
        draft_mt_mailbox: Arc<LatestDraftMailbox>,
        mt_pending: Arc<AtomicUsize>,
        metrics: Arc<SessionMetrics>,
        live_draft_translations: Arc<RwLock<HashMap<u64, LiveDraftTranslation>>>,
        shared_recent_context: Arc<RwLock<HashMap<AudioSourceKind, Vec<String>>>>,
        is_cloud_mt: bool,
        event_tx: Sender<SubtitleEvent>,
    ) {
        let mut streams: HashMap<AudioSourceKind, SourceStreamState> = HashMap::new();
        streams.insert(AudioSourceKind::System, SourceStreamState::new());
        streams.insert(AudioSourceKind::Microphone, SourceStreamState::new());

        let mut last_draft_by_source: HashMap<AudioSourceKind, (String, String)> = HashMap::new();
        // Per-source live draft MT throttle: (segment_id, last_dispatch_sample, last_char_len)
        let mut last_draft_mt_by_source: HashMap<AudioSourceKind, (u64, u64, usize)> =
            HashMap::new();
        // Smart Cloud RPM Budgeting:
        // First live translation of an utterance fires IMMEDIATELY (~0.5s); subsequent live
        // refreshes wait 950ms (cloud) / 480ms (local) with substantive word growth so we NEVER
        // flood free-tier cloud rate limits or starve Final MT!
        let draft_mt_interval_samples =
            SampleClock::ms_to_samples(if is_cloud_mt { 950 } else { 480 });
        let draft_mt_min_growth_latin = if is_cloud_mt { 14 } else { 7 };
        let draft_mt_min_growth_cjk = if is_cloud_mt { 5 } else { 3 };

        let silence_samples = SampleClock::ms_to_samples(config.endpoint_silence_ms.clamp(250, 1400));
        let max_segment_samples = SampleClock::ms_to_samples(config.max_segment_ms.clamp(2500, 12_000));
        // 3-tier adaptive clause endpointing:
        // - Tier 1 (< 35% max): wait full `endpoint_silence_ms` (420ms) so short rhetorical
        //   pauses never fracture sentences or create dangling fragments ("让。").
        // - Tier 2 (35%..65%): commit cleanly on any natural 180ms clause breath pause.
        // - Tier 3 (>= 65%): commit eagerly on any 100ms inter-word dip so fast speakers
        //   rarely hit a forced mid-word/mid-number hard split!
        let soft_mid_samples = (max_segment_samples * 35) / 100;
        let soft_mid_silence = SampleClock::ms_to_samples(180);
        let soft_high_samples = (max_segment_samples * 65) / 100;
        let soft_high_silence = SampleClock::ms_to_samples(100);
        let draft_interval_samples = SampleClock::ms_to_samples(
            if config.draft_interval_ms == 0 && draft_asr.is_some() {
                240
            } else {
                config.draft_interval_ms
            },
        );

        while let Ok(chunk) = audio_rx.recv() {
            if stop_flag.load(Ordering::Relaxed) {
                break;
            }
            if chunk.samples.is_empty() {
                continue;
            }

            // Compute RMS meter for UI audio visualizer (always live, never stalled!).
            let rms = compute_rms(&chunk.samples);
            let _ = event_tx.try_send(SubtitleEvent::AudioLevel {
                source: chunk.source,
                rms,
            });

            let vad = match chunk.source {
                AudioSourceKind::System => &vad_system,
                AudioSourceKind::Microphone => &vad_mic,
            };
            let speech_prob = match vad.speech_probability(&chunk.samples) {
                Ok(p) => p,
                Err(e) => {
                    warn!("VAD error: {e}");
                    0.0
                }
            };
            let is_speech = speech_prob >= vad.threshold();
            let chunk_end = chunk.start_sample + chunk.samples.len() as u64;

            let state = streams.get_mut(&chunk.source).unwrap();

            if is_speech {
                if !state.in_speech {
                    state.in_speech = true;
                    state.segment_id = next_segment_id.fetch_add(1, Ordering::Relaxed);
                    let preroll_len = state.preroll.len() as u64;
                    state.start_sample = chunk.start_sample.saturating_sub(preroll_len);
                    state.last_draft_sample = chunk.start_sample;
                    state.buffer.clear();
                    state.buffer.extend(state.preroll.iter().copied());
                    state.preroll.clear();
                    last_draft_by_source.remove(&chunk.source);
                }
                state.last_voice_sample = chunk_end;
                state.buffer.extend_from_slice(&chunk.samples);
            } else if state.in_speech {
                // Keep trailing silence slightly so ASR has natural word endings, and refresh
                // preroll with the fresh boundary silence so the next segment never inherits
                // stale audio from 5 seconds earlier!
                state.buffer.extend_from_slice(&chunk.samples);
                state.push_preroll(&chunk.samples);
            } else {
                state.push_preroll(&chunk.samples);
                continue;
            }

            let silence_elapsed = chunk_end.saturating_sub(state.last_voice_sample);
            let segment_len = state.buffer.len() as u64;
            let hit_silence = silence_elapsed >= silence_samples
                || (segment_len >= soft_mid_samples && silence_elapsed >= soft_mid_silence)
                || (segment_len >= soft_high_samples && silence_elapsed >= soft_high_silence);
            let hit_max_len = segment_len >= max_segment_samples;

            if hit_silence || hit_max_len {
                let end_sample = state.last_voice_sample.max(state.start_sample + 1);
                let active_ms =
                    SampleClock::samples_to_ms(end_sample.saturating_sub(state.start_sample));
                let forced_split = hit_max_len && !hit_silence;

                if active_ms >= 350 && state.buffer.len() >= (TARGET_SAMPLE_RATE as usize / 3) {
                    // On forced max-length split (continuous fast talker with zero pauses),
                    // search the trailing 1.2s for the deepest 60 ms energy valley to avoid cutting
                    // mid-word or mid-number, and carry a tight 120 ms overlap into the next segment!
                    let (commit_buf, carry_tail) = if forced_split {
                        split_at_energy_dip(&state.buffer, FORCED_SPLIT_OVERLAP_SAMPLES)
                    } else {
                        (std::mem::take(&mut state.buffer), Vec::new())
                    };

                    let start_ms = SampleClock::samples_to_ms(state.start_sample);
                    let end_ms = SampleClock::samples_to_ms(end_sample);

                    // Run Pass-1 fast SenseVoice (~35-55ms on CPU) on the complete committed
                    // clause right before dispatching Pass-2 Whisper so:
                    // 1. User gets the complete clause on screen almost instantaneously;
                    // 2. Pass-1 vs Pass-2 diff reflects genuine error corrections on the same audio!
                    let mut draft_fallback = last_draft_by_source.remove(&chunk.source);
                    let mut draft_is_full_clause = false;
                    let mut pass1_ms: u64 = 0;
                    if let Some(fast_asr) = &draft_asr {
                        if audio_rx.len() <= 4 {
                            let t_p1 = Instant::now();
                            if let Ok(res) = fast_asr.transcribe(&commit_buf) {
                                pass1_ms = t_p1.elapsed().as_millis() as u64;
                                let trimmed = res.text.trim();
                                if has_word_chars(trimmed) && !is_whisper_hallucination(trimmed) {
                                    draft_fallback =
                                        Some((trimmed.to_string(), res.detected_lang.clone()));
                                    draft_is_full_clause = true;
                                    let lang_now = target_lang.read().clone();
                                    let existing_tr = live_draft_translations
                                        .read()
                                        .get(&state.segment_id)
                                        .map(|d| d.translated_text.clone())
                                        .unwrap_or_default();
                                    let seg = SubtitleSegment {
                                        id: state.segment_id,
                                        session_id: session_id.clone(),
                                        source: chunk.source,
                                        start_ms,
                                        end_ms,
                                        detected_lang: res.detected_lang.clone(),
                                        target_lang: lang_now.clone(),
                                        source_text: trimmed.to_string(),
                                        translated_text: existing_tr,
                                        status: SubtitleStatus::Draft,
                                        prev_source_text: None,
                                        prev_translated_text: None,
                                        revision_count: 0,
                                        revision_kind: RevisionKind::None,
                                    };
                                    let _ = event_tx.try_send(SubtitleEvent::SegmentUpdated(seg));

                                    // Dispatch a parallel commit-time Draft MT snapshot whenever
                                    // the 3 cloud MT workers aren't saturated (`mt_pending < 3`)
                                    // and the clause grew meaningfully.
                                    if (!is_cloud_mt || mt_pending.load(Ordering::Acquire) < 3)
                                        && !should_skip_translation(trimmed, &res.detected_lang, &lang_now)
                                        && is_ready_for_draft_translation(trimmed)
                                    {
                                        let cur_chars = trimmed.chars().count();
                                        let prev_chars = last_draft_mt_by_source
                                            .get(&chunk.source)
                                            .filter(|(sid, _, _)| *sid == state.segment_id)
                                            .map(|(_, _, n)| *n)
                                            .unwrap_or(0);
                                        if prev_chars == 0 || cur_chars >= prev_chars + 10 {
                                            last_draft_mt_by_source.insert(
                                                chunk.source,
                                                (state.segment_id, chunk_end, cur_chars),
                                            );
                                            let _ = &shared_recent_context;
                                            draft_mt_mailbox.push(DraftMtJob {
                                                session_id: session_id.clone(),
                                                segment_id: state.segment_id,
                                                source: chunk.source,
                                                start_ms,
                                                end_ms,
                                                detected_lang: res.detected_lang,
                                                target_lang: lang_now,
                                                source_text: trimmed.to_string(),
                                                context: Vec::new(),
                                                created_at: Instant::now(),
                                            });
                                        }
                                    }
                                }
                            }
                        }
                    }

                    metrics.vad_commits.fetch_add(1, Ordering::Relaxed);
                    if forced_split {
                        metrics.forced_splits.fetch_add(1, Ordering::Relaxed);
                    }
                    let committed_at = Instant::now();
                    let audio_ms = commit_buf.len() * 1000 / (TARGET_SAMPLE_RATE as usize);
                    info!(
                        "[VAD_COMMIT] seg=#{} src={:?} audio_ms={} split={} pass1_ms={} draft_chars={} audio_q={} refine_q={} mt_pending={}",
                        state.segment_id,
                        chunk.source,
                        audio_ms,
                        if forced_split { "forced" } else { "natural" },
                        pass1_ms,
                        draft_fallback.as_ref().map(|(t, _)| t.chars().count()).unwrap_or(0),
                        audio_rx.len(),
                        refine_tx.len(),
                        mt_pending.load(Ordering::Relaxed),
                    );
                    let job = RefineJob {
                        segment_id: state.segment_id,
                        source: chunk.source,
                        start_ms,
                        end_ms,
                        samples_16k: commit_buf,
                        draft_fallback,
                        draft_is_full_clause,
                        was_forced_split: forced_split,
                        committed_at,
                    };
                    if let Err(TrySendError::Full(_)) = refine_tx.try_send(job) {
                        warn!("Pass-2 refine queue full; dropping oldest stall to stay real-time");
                    }

                    state.reset();
                    if !carry_tail.is_empty() {
                        // Start the next segment smoothly with the carried overlap.
                        state.in_speech = true;
                        state.segment_id = next_segment_id.fetch_add(1, Ordering::Relaxed);
                        state.start_sample =
                            chunk_end.saturating_sub(carry_tail.len() as u64);
                        state.last_voice_sample = chunk_end;
                        state.last_draft_sample = chunk_end;
                        state.buffer = carry_tail;
                    }
                } else {
                    state.reset();
                    last_draft_by_source.remove(&chunk.source);
                }
            } else if let Some(fast_asr) = &draft_asr {
                // Pass 1: Ultra-fast real-time Draft on CPU (~35-120ms) while speaker is talking!
                // Dynamically relax interval once buffer exceeds 2.0s and skip whenever audio_rx > 2
                // so Thread 1 NEVER falls behind real-time audio!
                let effective_draft_interval = if state.buffer.len() >= (TARGET_SAMPLE_RATE as usize * 2) {
                    draft_interval_samples.max(SampleClock::ms_to_samples(450))
                } else {
                    draft_interval_samples
                };
                if effective_draft_interval > 0
                    && audio_rx.len() <= 2
                    && chunk_end.saturating_sub(state.last_draft_sample) >= effective_draft_interval
                    && state.buffer.len() >= (TARGET_SAMPLE_RATE as usize * 35 / 100)
                {
                    state.last_draft_sample = chunk_end;
                    let lang_now = target_lang.read().clone();
                    if let Ok(res) = fast_asr.transcribe(&state.buffer) {
                        let trimmed = res.text.trim();
                        if has_word_chars(trimmed) && !is_whisper_hallucination(trimmed) {
                            last_draft_by_source
                                .insert(chunk.source, (trimmed.to_string(), res.detected_lang.clone()));
                            let start_ms = SampleClock::samples_to_ms(state.start_sample);
                            let end_ms = SampleClock::samples_to_ms(chunk_end);
                            let existing_tr = live_draft_translations
                                .read()
                                .get(&state.segment_id)
                                .map(|d| d.translated_text.clone())
                                .unwrap_or_default();
                            let seg = SubtitleSegment {
                                id: state.segment_id,
                                session_id: session_id.clone(),
                                source: chunk.source,
                                start_ms,
                                end_ms,
                                detected_lang: res.detected_lang.clone(),
                                target_lang: lang_now.clone(),
                                source_text: trimmed.to_string(),
                                translated_text: existing_tr,
                                status: SubtitleStatus::Draft,
                                prev_source_text: None,
                                prev_translated_text: None,
                                revision_count: 0,
                                revision_kind: RevisionKind::None,
                            };
                            let _ = event_tx.try_send(SubtitleEvent::SegmentUpdated(seg));

                            // Trigger simultaneous live Draft Translation whenever the 3 cloud MT
                            // workers aren't saturated (`mt_pending < 3`) so the user ALWAYS gets
                            // live translation while speaking without starving Final MT!
                            if (!is_cloud_mt || mt_pending.load(Ordering::Acquire) < 3)
                                && !should_skip_translation(trimmed, &res.detected_lang, &lang_now)
                                && is_ready_for_draft_translation(trimmed)
                            {
                                let cur_chars = trimmed.chars().count();
                                let has_cjk = trimmed.chars().any(|c| {
                                    ('\u{4E00}'..='\u{9FFF}').contains(&c)
                                        || ('\u{3040}'..='\u{30FF}').contains(&c)
                                        || ('\u{AC00}'..='\u{D7AF}').contains(&c)
                                });
                                let min_growth = if has_cjk {
                                    draft_mt_min_growth_cjk
                                } else {
                                    draft_mt_min_growth_latin
                                };
                                let should_dispatch = match last_draft_mt_by_source.get(&chunk.source)
                                {
                                    Some((sid, last_sample, last_len))
                                        if *sid == state.segment_id =>
                                    {
                                        chunk_end.saturating_sub(*last_sample)
                                            >= draft_mt_interval_samples
                                            && cur_chars >= last_len.saturating_add(min_growth)
                                    }
                                    // First translation of this live utterance fires immediately!
                                    _ => true,
                                };
                                if should_dispatch {
                                    last_draft_mt_by_source.insert(
                                        chunk.source,
                                        (state.segment_id, chunk_end, cur_chars),
                                    );
                                    draft_mt_mailbox.push(DraftMtJob {
                                        session_id: session_id.clone(),
                                        segment_id: state.segment_id,
                                        source: chunk.source,
                                        start_ms,
                                        end_ms,
                                        detected_lang: res.detected_lang,
                                        target_lang: lang_now,
                                        source_text: trimmed.to_string(),
                                        context: Vec::new(),
                                        created_at: Instant::now(),
                                    });
                                }
                            }
                        }
                    }
                }
            }
        }

        // Only flush remaining in-flight audio if channel closed naturally without an explicit stop;
        // on explicit user stop, exit immediately without running extra ASR passes!
        if !stop_flag.load(Ordering::Relaxed) {
            for (source, state) in streams.iter_mut() {
                if state.in_speech && state.buffer.len() >= (TARGET_SAMPLE_RATE as usize / 3) {
                    let commit_buf = std::mem::take(&mut state.buffer);
                    let mut draft_fallback = last_draft_by_source.remove(source);
                    let mut draft_is_full_clause = false;
                    if let Some(fast_asr) = &draft_asr {
                        if let Ok(res) = fast_asr.transcribe(&commit_buf) {
                            let trimmed = res.text.trim();
                            if !trimmed.is_empty() && !is_whisper_hallucination(trimmed) {
                                draft_fallback = Some((trimmed.to_string(), res.detected_lang));
                                draft_is_full_clause = true;
                            }
                        }
                    }
                    let job = RefineJob {
                        segment_id: state.segment_id,
                        source: *source,
                        start_ms: SampleClock::samples_to_ms(state.start_sample),
                        end_ms: SampleClock::samples_to_ms(state.last_voice_sample),
                        samples_16k: commit_buf,
                        draft_fallback,
                        draft_is_full_clause,
                        was_forced_split: false,
                        committed_at: Instant::now(),
                    };
                    let _ = refine_tx.send(job);
                    state.reset();
                }
            }
        }
        info!("babel-vad-draft-worker exited cleanly");
    }

    /// Thread 2: High-accuracy Pass-2 ASR with rolling cross-sentence context prompt.
    /// Corrects Pass-1 Drafts in-place (same `segment_id`) and forwards refined clauses
    /// plus recent context to Thread 3 (Contextual Translation).
    #[allow(clippy::too_many_arguments)]
    fn run_refine_loop(
        session_id: String,
        refine_rx: Receiver<RefineJob>,
        stop_flag: Arc<AtomicBool>,
        refine_busy: Arc<AtomicBool>,
        mt_pending: Arc<AtomicUsize>,
        metrics: Arc<SessionMetrics>,
        is_cloud_asr: bool,
        explicit_non_zh: bool,
        target_lang: Arc<RwLock<String>>,
        final_asr: Arc<dyn AsrRecognizer>,
        mt_tx: Sender<TranslationJob>,
        persister: Option<Arc<dyn SegmentPersister>>,
        aec: Arc<EchoGuard>,
        finalized_segments: Arc<RwLock<HashSet<u64>>>,
        live_draft_translations: Arc<RwLock<HashMap<u64, LiveDraftTranslation>>>,
        shared_recent_context: Arc<RwLock<HashMap<AudioSourceKind, Vec<String>>>>,
        event_tx: Sender<SubtitleEvent>,
    ) {
        let mut recent_context_by_source: HashMap<AudioSourceKind, VecDeque<String>> =
            HashMap::new();
        recent_context_by_source.insert(AudioSourceKind::System, VecDeque::with_capacity(4));
        recent_context_by_source.insert(AudioSourceKind::Microphone, VecDeque::with_capacity(4));
        let mut last_lang_by_source: HashMap<AudioSourceKind, String> = HashMap::new();

        while let Ok(job) = refine_rx.recv() {
            if stop_flag.load(Ordering::Relaxed) {
                break;
            }

            let ctx_queue = recent_context_by_source.get_mut(&job.source).unwrap();
            let context_hint: Option<String> = if ctx_queue.is_empty() {
                None
            } else {
                // Feed last ~110 chars of finalized speech into Whisper's prompt attention
                // so names, domain terms, and continuation grammar stay coherent!
                let joined = ctx_queue.iter().cloned().collect::<Vec<_>>().join(" ");
                let tail: String = joined
                    .chars()
                    .rev()
                    .take(110)
                    .collect::<Vec<_>>()
                    .into_iter()
                    .rev()
                    .collect();
                Some(tail)
            };

            // Two-Pass Language Consensus:
            // If Pass-1 (SenseVoice) confidently detected Chinese (with >=2 CJK chars) AND
            // either the segment is short (<2.2s) or the previous sentence was also Chinese,
            // hint `zh` to Pass-2 Whisper so English hotwords never pull Chinese speech into English.
            // (Whisper in `zh` mode still preserves embedded English terms like Twitch/Docker/ETF!)
            let prev_lang = last_lang_by_source.get(&job.source).map(String::as_str);
            let lang_hint: Option<&str> = match &job.draft_fallback {
                Some((draft_text, draft_lang)) => {
                    let has_kana_or_hangul = draft_text.chars().any(|c| {
                        ('\u{3040}'..='\u{30FF}').contains(&c)
                            || ('\u{FF65}'..='\u{FF9F}').contains(&c)
                            || ('\u{AC00}'..='\u{D7AF}').contains(&c)
                    });
                    let cjk_count = draft_text
                        .chars()
                        .filter(|c| ('\u{4E00}'..='\u{9FFF}').contains(c))
                        .count();
                    let dur_ms = job.end_ms.saturating_sub(job.start_ms);
                    if !has_kana_or_hangul
                        && draft_lang.eq_ignore_ascii_case("zh")
                        && cjk_count >= 2
                        && (dur_ms <= 2_400 || prev_lang == Some("zh"))
                    {
                        Some("zh")
                    } else {
                        None
                    }
                }
                None => None,
            };

            let draft_text_snapshot = job.draft_fallback.as_ref().map(|(t, _)| t.clone());

            // Smart Local Hybrid CJK-ITN Routing:
            // In local mode, SenseVoice-Small (trained on 400k+ hours of Chinese with native ITN)
            // dramatically outperforms local quantized Whisper on Mandarin digits/quantities
            // (e.g. "4090的4倍多", "1599美元", "6800美元", "512", "568", "65504", "3.5%") and
            // Chinese technical homophones ("矩阵乘法", "出厂屏蔽", "累加"), while avoiding
            // Whisper's digit hallucinations ("4倍多"->"400多", "510"->"510万元", "RTX6000"->"RTX60").
            // Meanwhile ALL English / Japanese / Korean / European clauses still route to Pass-2
            // Whisper Metal for top-tier accuracy!
            let use_local_sensevoice_zh = !is_cloud_asr
                && !explicit_non_zh
                && job.draft_is_full_clause
                && matches!(
                    &job.draft_fallback,
                    Some((draft_text, draft_lang)) if {
                        let has_kana_or_hangul = draft_text.chars().any(|c| {
                            ('\u{3040}'..='\u{30FF}').contains(&c)
                                || ('\u{FF65}'..='\u{FF9F}').contains(&c)
                                || ('\u{AC00}'..='\u{D7AF}').contains(&c)
                        });
                        let cjk = draft_text
                            .chars()
                            .filter(|c| ('\u{4E00}'..='\u{9FFF}').contains(c))
                            .count();
                        let latin = draft_text
                            .chars()
                            .filter(|c| c.is_ascii_alphabetic())
                            .count();
                        !has_kana_or_hangul
                            && draft_lang.eq_ignore_ascii_case("zh")
                            && cjk >= 4
                            && cjk * 2 >= latin
                    }
                );

            let t_asr = Instant::now();
            // Cloud ASR Congestion Drain Fast-Path:
            // If Cloud ASR stalled and >= 2 newer clauses are already queued in `refine_rx`,
            // immediately drain via the already-computed full-clause local Pass-1 SenseVoice
            // transcript in 0ms so latency can NEVER snowball into 20-50s avalanches!
            let cloud_asr_congested_bypass = is_cloud_asr
                && refine_rx.len() >= 2
                && job.draft_is_full_clause
                && job.draft_fallback.is_some();
            let asr_engine_tag = if use_local_sensevoice_zh {
                "local_sv_zh"
            } else if cloud_asr_congested_bypass {
                "cloud_bypass_local"
            } else if is_cloud_asr {
                "cloud"
            } else {
                "local_pass2"
            };
            let asr_out = if use_local_sensevoice_zh || cloud_asr_congested_bypass {
                job.draft_fallback.map(|(text, lang)| crate::traits::AsrResult {
                    text,
                    detected_lang: lang,
                })
            } else {
                refine_busy.store(true, Ordering::Release);
                let raw_asr = final_asr.transcribe_with_context(
                    &job.samples_16k,
                    context_hint.as_deref(),
                    lang_hint,
                );
                refine_busy.store(false, Ordering::Release);
                match raw_asr {
                    Ok(res) if !res.text.trim().is_empty() => Some(res),
                    _ => job.draft_fallback.map(|(text, lang)| crate::traits::AsrResult {
                        text,
                        detected_lang: lang,
                    }),
                }
            };
            let asr_ms = t_asr.elapsed().as_millis() as u64;
            let audio_ms = job.samples_16k.len() * 1000 / (TARGET_SAMPLE_RATE as usize);
            metrics.asr_count.fetch_add(1, Ordering::Relaxed);
            metrics.asr_total_ms.fetch_add(asr_ms, Ordering::Relaxed);

            let Some(res) = asr_out else {
                continue;
            };
            let cleaned_text = clean_premature_period(res.text.trim(), job.was_forced_split);
            let trimmed = cleaned_text.as_str();
            if !has_word_chars(trimmed) || is_whisper_hallucination(trimmed) {
                continue;
            }
            if !res.detected_lang.is_empty() && res.detected_lang != "auto" {
                last_lang_by_source.insert(job.source, res.detected_lang.clone());
            }

            // Layer 2 text-level echo deduplication: drop speaker bleed picked up by mic.
            if job.source == AudioSourceKind::System {
                aec.record_system_text(job.end_ms, trimmed);
            } else if aec.is_mic_text_echo(job.end_ms, trimmed) {
                info!("AEC text-dedup dropped mic speaker bleed: '{trimmed}'");
                continue;
            }

            // Track retroactive Pass-1 -> Pass-2 source text refinement whenever Pass-2
            // meaningfully corrected the real-time full-clause Draft!
            let (prev_source_text, revision_count, revision_kind) = match draft_text_snapshot {
                Some(ref draft)
                    if (job.draft_is_full_clause || draft.chars().count() * 10 >= trimmed.chars().count() * 6)
                        && text_meaningfully_changed(draft, trimmed) =>
                {
                    (Some(draft.clone()), 1, RevisionKind::AutoLookback)
                }
                _ => (None, 0, RevisionKind::None),
            };

            // Mark segment finalized so Thread 5 (Draft MT) stops emitting draft updates for it,
            // and harvest any existing live draft translation so UI never flashes blank!
            {
                let mut fin = finalized_segments.write();
                fin.insert(job.segment_id);
                if fin.len() > 128 {
                    let cutoff = job.segment_id.saturating_sub(64);
                    fin.retain(|&id| id >= cutoff);
                }
            }
            let raw_carried = {
                let mut map = live_draft_translations.write();
                let v = map.remove(&job.segment_id).unwrap_or_default();
                if map.len() > 64 {
                    let cutoff = job.segment_id.saturating_sub(32);
                    map.retain(|&id, _| id >= cutoff);
                }
                v
            };

            let lang_now = target_lang.read().clone();
            let skip_mt = should_skip_translation(trimmed, &res.detected_lang, &lang_now);
            let carried_draft = if skip_mt {
                LiveDraftTranslation::default()
            } else {
                raw_carried
            };

            let seg = SubtitleSegment {
                id: job.segment_id,
                session_id: session_id.clone(),
                source: job.source,
                start_ms: job.start_ms,
                end_ms: job.end_ms,
                detected_lang: res.detected_lang,
                target_lang: lang_now,
                source_text: trimmed.to_string(),
                translated_text: String::new(),
                status: SubtitleStatus::Final,
                prev_source_text,
                prev_translated_text: None,
                revision_count,
                revision_kind,
            };

            // Emit Pass-2 refined text immediately (carrying over live draft translation in the
            // UI event so translation never blinks blank while Final MT polishes it!).
            let mut ui_seg = seg.clone();
            ui_seg.translated_text = carried_draft.translated_text.clone();
            let _ = event_tx.try_send(SubtitleEvent::SegmentUpdated(ui_seg));
            if let Some(p) = &persister {
                let _ = p.upsert_segment(&seg);
            }

            let mt_ctx: Vec<String> = ctx_queue.iter().cloned().collect();
            ctx_queue.push_back(trimmed.to_string());
            if ctx_queue.len() > 2 {
                ctx_queue.pop_front();
            }
            shared_recent_context
                .write()
                .insert(job.source, ctx_queue.iter().cloned().collect());

            let preview: String = trimmed.chars().take(48).collect();
            info!(
                "[ASR_FINAL] seg=#{} engine={} asr_ms={} audio_ms={} lang={} chars={} revised={} mt_pending={} text={:?}",
                job.segment_id,
                asr_engine_tag,
                asr_ms,
                audio_ms,
                seg.detected_lang,
                trimmed.chars().count(),
                revision_count,
                mt_pending.load(Ordering::Relaxed),
                preview,
            );

            if mt_tx
                .try_send(TranslationJob {
                    segment: seg,
                    context: mt_ctx,
                    carried_draft,
                    committed_at: job.committed_at,
                    queued_at: Instant::now(),
                })
                .is_ok()
            {
                mt_pending.fetch_add(1, Ordering::AcqRel);
            }
        }
        info!("babel-refine-worker exited cleanly");
    }

    /// Thread 5: Real-Time Simultaneous Draft Translation worker.
    /// Reads the latest-only Draft ASR mailbox and streams live translations directly into the
    /// active Draft segment while the speaker is still talking.
    #[allow(clippy::too_many_arguments)]
    fn run_draft_mt_loop(
        mailbox: Arc<LatestDraftMailbox>,
        stop_flag: Arc<AtomicBool>,
        refine_busy: Arc<AtomicBool>,
        mt_busy: Arc<AtomicBool>,
        mt_pending: Arc<AtomicUsize>,
        metrics: Arc<SessionMetrics>,
        is_cloud_mt: bool,
        finalized_segments: Arc<RwLock<HashSet<u64>>>,
        live_draft_translations: Arc<RwLock<HashMap<u64, LiveDraftTranslation>>>,
        translator: Arc<dyn Translator>,
        event_tx: Sender<SubtitleEvent>,
    ) {
        let mut cloud_backoff_until: Option<Instant> = None;

        while let Some(job) = mailbox.take_blocking() {
            if stop_flag.load(Ordering::Relaxed) {
                break;
            }
            // Drop stale drafts (> 2s old) or already-finalized segments immediately!
            if job.created_at.elapsed() > Duration::from_millis(2000)
                || finalized_segments.read().contains(&job.segment_id)
            {
                continue;
            }
            // In cloud mode, Final MT has priority once all 3 workers are saturated (`mt_pending >= 3`);
            // when workers have spare headroom (`0..2`), keep live Draft MT streaming smoothly!
            if is_cloud_mt && mt_pending.load(Ordering::Acquire) >= 3 {
                metrics.draft_mt_skipped_busy.fetch_add(1, Ordering::Relaxed);
                continue;
            }
            if should_skip_translation(&job.source_text, &job.detected_lang, &job.target_lang) {
                continue;
            }
            if let Some(until) = cloud_backoff_until {
                if Instant::now() < until {
                    continue;
                }
                cloud_backoff_until = None;
            }
            // In local GPU mode, yield to Pass-2 Whisper & Final MT so Draft MT never stalls GPU!
            if !is_cloud_mt {
                let mut waited = 0;
                while (refine_busy.load(Ordering::Acquire) || mt_busy.load(Ordering::Acquire))
                    && !stop_flag.load(Ordering::Relaxed)
                    && waited < 8
                {
                    thread::sleep(Duration::from_millis(40));
                    waited += 1;
                }
                if stop_flag.load(Ordering::Relaxed)
                    || refine_busy.load(Ordering::Acquire)
                    || mt_busy.load(Ordering::Acquire)
                    || finalized_segments.read().contains(&job.segment_id)
                {
                    continue;
                }
            }

            let prev_tr = live_draft_translations
                .read()
                .get(&job.segment_id)
                .map(|d| d.translated_text.clone())
                .unwrap_or_default();
            let prev_tr_chars = prev_tr.chars().count();

            let seg_base = SubtitleSegment {
                id: job.segment_id,
                session_id: job.session_id.clone(),
                source: job.source,
                start_ms: job.start_ms,
                end_ms: job.end_ms,
                detected_lang: job.detected_lang.clone(),
                target_lang: job.target_lang.clone(),
                source_text: job.source_text.clone(),
                translated_text: String::new(),
                status: SubtitleStatus::Draft,
                prev_source_text: None,
                prev_translated_text: None,
                revision_count: 0,
                revision_kind: RevisionKind::None,
            };

            let mut acc = String::new();
            let ev_tx = event_tx.clone();
            let fin_ref = Arc::clone(&finalized_segments);
            let live_tr_ref = Arc::clone(&live_draft_translations);
            let stop_ref = Arc::clone(&stop_flag);
            let seg_id = job.segment_id;
            let src_for_cb = job.source_text.clone();
            let tgt_for_cb = job.target_lang.clone();

            let t_dmt = Instant::now();
            let mut dmt_ttft_ms: Option<u64> = None;
            let result = translator.translate_streaming(
                &job.source_text,
                &job.detected_lang,
                &job.target_lang,
                &job.context,
                &mut |token| {
                    if dmt_ttft_ms.is_none() {
                        dmt_ttft_ms = Some(t_dmt.elapsed().as_millis() as u64);
                    }
                    if stop_ref.load(Ordering::Relaxed) || fin_ref.read().contains(&seg_id) {
                        return;
                    }
                    acc.push_str(token);
                    let clean = acc.trim();
                    if clean.is_empty() {
                        return;
                    }
                    // Prefix-aware ultra-low-latency streaming:
                    // - On first live translation (`prev_tr.is_empty()`), emit EVERY token immediately!
                    // - While re-emitting the identical prefix of `prev_tr`, hold silently so text
                    //   never shrinks; the instant new words extend past `prev_tr` (or rephrase with
                    //   >= 4 chars & >= 50% length), stream every new token immediately!
                    let is_shrinking_prefix =
                        !prev_tr.is_empty() && prev_tr.starts_with(clean) && clean.len() < prev_tr.len();
                    let cur_chars = clean.chars().count();
                    let ready_to_emit = prev_tr.is_empty()
                        || (!is_shrinking_prefix
                            && (clean.len() >= prev_tr.len()
                                || (cur_chars >= 4 && cur_chars * 2 >= prev_tr_chars)));
                    if ready_to_emit {
                        live_tr_ref.write().insert(
                            seg_id,
                            LiveDraftTranslation {
                                source_text: src_for_cb.clone(),
                                target_lang: tgt_for_cb.clone(),
                                translated_text: clean.to_string(),
                                is_complete: false,
                            },
                        );
                        let mut streaming_seg = seg_base.clone();
                        streaming_seg.translated_text = clean.to_string();
                        let _ = ev_tx.try_send(SubtitleEvent::SegmentUpdated(streaming_seg));
                    }
                },
            );
            let dmt_total_ms = t_dmt.elapsed().as_millis() as u64;

            match result {
                Ok(final_draft_tr) => {
                    metrics.draft_mt_ok.fetch_add(1, Ordering::Relaxed);
                    let clean = final_draft_tr.trim();
                    info!(
                        "[DRAFT_MT] seg=#{} ttft_ms={} total_ms={} src_chars={} tr_chars={} finalized={}",
                        seg_id,
                        dmt_ttft_ms.unwrap_or(dmt_total_ms),
                        dmt_total_ms,
                        job.source_text.chars().count(),
                        clean.chars().count(),
                        finalized_segments.read().contains(&seg_id),
                    );
                    if !clean.is_empty()
                        && !stop_flag.load(Ordering::Relaxed)
                        && !finalized_segments.read().contains(&seg_id)
                    {
                        live_draft_translations.write().insert(
                            seg_id,
                            LiveDraftTranslation {
                                source_text: job.source_text.clone(),
                                target_lang: job.target_lang.clone(),
                                translated_text: clean.to_string(),
                                is_complete: true,
                            },
                        );
                        let mut done_seg = seg_base;
                        done_seg.translated_text = clean.to_string();
                        let _ = event_tx.try_send(SubtitleEvent::SegmentUpdated(done_seg));
                    }
                }
                Err(e) => {
                    metrics.draft_mt_err.fetch_add(1, Ordering::Relaxed);
                    // Draft MT is best-effort: never surface transient errors or disrupt Final MT.
                    warn!(
                        "[DRAFT_MT_ERR] seg=#{} total_ms={} err={}",
                        seg_id, dmt_total_ms, e
                    );
                    if is_cloud_mt {
                        cloud_backoff_until = Some(Instant::now() + Duration::from_secs(3));
                    }
                }
            }
        }
        info!("babel-draft-mt-worker exited cleanly");
    }

    #[allow(clippy::too_many_arguments)]
    fn run_lookback_loop(
        lookback_rx: Receiver<(SubtitleSegment, LookbackTranslationContext)>,
        stop_flag: Arc<AtomicBool>,
        refine_busy: Arc<AtomicBool>,
        mt_busy: Arc<AtomicBool>,
        mt_pending: Arc<AtomicUsize>,
        metrics: Arc<SessionMetrics>,
        is_cloud_mt: bool,
        translator: Arc<dyn Translator>,
        persister: Option<Arc<dyn SegmentPersister>>,
        event_tx: Sender<SubtitleEvent>,
    ) {
        while let Ok((mut prev_seg, lookback)) = lookback_rx.recv() {
            if stop_flag.load(Ordering::Relaxed) {
                break;
            }
            // Never let background lookback steal cloud API quota when live Final MT has pending work!
            if is_cloud_mt && mt_pending.load(Ordering::Acquire) > 0 {
                continue;
            }
            // In local GPU mode, wait briefly for Whisper & Live MT idle windows so
            // lookback never contends for Apple Metal GPU.
            if !is_cloud_mt {
                let mut waited = 0;
                while (refine_busy.load(Ordering::Acquire) || mt_busy.load(Ordering::Acquire))
                    && !stop_flag.load(Ordering::Relaxed)
                    && waited < 25
                {
                    std::thread::sleep(std::time::Duration::from_millis(60));
                    waited += 1;
                }
                if stop_flag.load(Ordering::Relaxed) {
                    break;
                }
            }

            let t_lb = Instant::now();
            if let Ok(refined_tr) = translator.refine_translation_with_context(
                &prev_seg.source_text,
                &prev_seg.detected_lang,
                &prev_seg.target_lang,
                &lookback,
            ) {
                let lb_ms = t_lb.elapsed().as_millis() as u64;
                let refined_clean = refined_tr.trim();
                // Strict anti-echo length guard: reject multi-sentence context leaks!
                let old_chars = prev_seg.translated_text.chars().count();
                let new_chars = refined_clean.chars().count();
                let len_reasonable = new_chars <= old_chars.saturating_mul(2) + 18;
                let changed = !refined_clean.is_empty()
                    && len_reasonable
                    && text_meaningfully_changed(&prev_seg.translated_text, refined_clean);
                info!(
                    "[LOOKBACK] seg=#{} ms={} changed={}",
                    prev_seg.id, lb_ms, changed
                );
                if changed {
                    metrics.lookback_applied.fetch_add(1, Ordering::Relaxed);
                    if prev_seg.prev_translated_text.is_none() {
                        prev_seg.prev_translated_text = Some(prev_seg.translated_text.clone());
                    }
                    prev_seg.translated_text = refined_clean.to_string();
                    prev_seg.revision_count = prev_seg.revision_count.saturating_add(1);
                    prev_seg.revision_kind = RevisionKind::AutoLookback;
                    if let Some(p) = &persister {
                        let _ = p.upsert_segment(&prev_seg);
                    }
                    let _ = event_tx.try_send(SubtitleEvent::SegmentUpdated(prev_seg));
                }
            }
        }
        info!("babel-lookback-worker exited cleanly");
    }

    #[allow(clippy::too_many_arguments)]
    fn run_mt_loop(
        worker_idx: usize,
        mt_rx: Receiver<TranslationJob>,
        stop_flag: Arc<AtomicBool>,
        mt_busy: Arc<AtomicBool>,
        mt_pending: Arc<AtomicUsize>,
        metrics: Arc<SessionMetrics>,
        is_cloud_mt: bool,
        translator: Arc<dyn Translator>,
        lookback_tx: Sender<(SubtitleSegment, LookbackTranslationContext)>,
        persister: Option<Arc<dyn SegmentPersister>>,
        recent_by_source: Arc<Mutex<HashMap<AudioSourceKind, VecDeque<SubtitleSegment>>>>,
        event_tx: Sender<SubtitleEvent>,
    ) {
        struct PendingDecGuard(Arc<AtomicUsize>);
        impl Drop for PendingDecGuard {
            fn drop(&mut self) {
                let _ = self
                    .0
                    .try_update(Ordering::AcqRel, Ordering::Relaxed, |v| Some(v.saturating_sub(1)));
            }
        }

        while let Ok(mut job) = mt_rx.recv() {
            let _pending_guard = PendingDecGuard(Arc::clone(&mt_pending));
            if stop_flag.load(Ordering::Relaxed) {
                break;
            }
            if should_skip_translation(
                &job.segment.source_text,
                &job.segment.detected_lang,
                &job.segment.target_lang,
            ) {
                job.segment.translated_text.clear();
                if let Some(p) = &persister {
                    let _ = p.upsert_segment(&job.segment);
                }
                let _ = event_tx.try_send(SubtitleEvent::SegmentUpdated(job.segment.clone()));
                {
                    let mut map = recent_by_source.lock();
                    let win = map
                        .entry(job.segment.source)
                        .or_insert_with(|| VecDeque::with_capacity(5));
                    win.push_back(job.segment);
                    if win.len() > 4 {
                        win.pop_front();
                    }
                }
                continue;
            }

            let queue_wait_ms = job.queued_at.elapsed().as_millis() as u64;

            // Zero-latency Draft-MT reuse fast-path:
            // If Thread 5 (Draft MT) ALREADY completed translating the exact same source text
            // for the same target language while Pass-2 ASR was running, commit in 0 ms instead
            // of paying another 400-800ms duplicate HTTP/GPU round-trip! (Cross-sentence lookback
            // still runs asynchronously on Thread 4 when the next clause lands.)
            let can_reuse_draft_mt = job.carried_draft.is_complete
                && !job.carried_draft.translated_text.is_empty()
                && job.carried_draft.target_lang == job.segment.target_lang
                && !text_meaningfully_changed(&job.carried_draft.source_text, &job.segment.source_text);

            let t_mt = Instant::now();
            let mut mt_ttft_ms: Option<u64> = None;
            let result = if can_reuse_draft_mt {
                mt_ttft_ms = Some(0);
                Ok(job.carried_draft.translated_text.clone())
            } else {
                let mut acc = String::new();
                let seg_base = job.segment.clone();
                let ev_tx = event_tx.clone();
                let carried = job.carried_draft.translated_text.clone();
                let carried_chars = carried.chars().count();
                mt_busy.store(true, Ordering::Release);
                let res = translator.translate_streaming(
                    &job.segment.source_text,
                    &job.segment.detected_lang,
                    &job.segment.target_lang,
                    &job.context,
                    &mut |token| {
                        if mt_ttft_ms.is_none() {
                            mt_ttft_ms = Some(t_mt.elapsed().as_millis() as u64);
                        }
                        acc.push_str(token);
                        let clean = acc.trim();
                        if clean.is_empty() {
                            return;
                        }
                        // Prefix-aware streaming for Final MT:
                        // - No carried draft -> stream every token immediately.
                        // - Carrying live draft -> avoid shrinking identical prefix; the moment Final MT
                        //   extends past the draft or reaches >= 4 chars & >= 50% length, stream live!
                        let is_shrinking_prefix =
                            !carried.is_empty() && carried.starts_with(clean) && clean.len() < carried.len();
                        let cur_chars = clean.chars().count();
                        if carried.is_empty()
                            || (!is_shrinking_prefix
                                && (clean.len() >= carried.len()
                                    || (cur_chars >= 4 && cur_chars * 2 >= carried_chars)))
                        {
                            let mut streaming_seg = seg_base.clone();
                            streaming_seg.translated_text = clean.to_string();
                            let _ = ev_tx.try_send(SubtitleEvent::SegmentUpdated(streaming_seg));
                        }
                    },
                );
                mt_busy.store(false, Ordering::Release);
                res
            };
            let mt_total_ms = t_mt.elapsed().as_millis() as u64;
            let e2e_ms = job.committed_at.elapsed().as_millis() as u64;

            match result {
                Ok(final_translation) => {
                    job.segment.translated_text = final_translation.trim().to_string();
                    let ttft = mt_ttft_ms.unwrap_or(mt_total_ms);
                    if can_reuse_draft_mt {
                        metrics.final_mt_reused_0ms.fetch_add(1, Ordering::Relaxed);
                    } else {
                        metrics.final_mt_streamed.fetch_add(1, Ordering::Relaxed);
                        metrics.final_mt_ttft_sum_ms.fetch_add(ttft, Ordering::Relaxed);
                        metrics.final_mt_total_sum_ms.fetch_add(mt_total_ms, Ordering::Relaxed);
                    }
                    metrics.e2e_sum_ms.fetch_add(e2e_ms, Ordering::Relaxed);
                    SessionMetrics::record_max(&metrics.e2e_max_ms, e2e_ms);
                    info!(
                        "[FINAL_MT] seg=#{} w={} mode={} queue_ms={} ttft_ms={} total_ms={} e2e_ms={} src_chars={} tr_chars={} pending={}",
                        job.segment.id,
                        worker_idx,
                        if can_reuse_draft_mt { "reused_0ms" } else { "streamed" },
                        queue_wait_ms,
                        ttft,
                        mt_total_ms,
                        e2e_ms,
                        job.segment.source_text.chars().count(),
                        job.segment.translated_text.chars().count(),
                        mt_pending.load(Ordering::Relaxed),
                    );
                    if let Some(p) = &persister {
                        let _ = p.upsert_segment(&job.segment);
                    }
                    let _ = event_tx.try_send(SubtitleEvent::SegmentUpdated(job.segment.clone()));

                    // Record into shared per-source window (kept sorted by segment ID because
                    // parallel cloud workers can occasionally finish slightly out-of-order!)
                    let lookback_candidate: Option<(SubtitleSegment, LookbackTranslationContext)> = {
                        let mut map = recent_by_source.lock();
                        let win = map
                            .entry(job.segment.source)
                            .or_insert_with(|| VecDeque::with_capacity(5));
                        if let Some(pos) = win.iter().position(|s| s.id > job.segment.id) {
                            win.insert(pos, job.segment.clone());
                        } else {
                            win.push_back(job.segment.clone());
                        }
                        while win.len() > 4 {
                            win.pop_front();
                        }

                        // Smart lookback gating: ONLY trigger background lookback when Final MT has
                        // zero queued backlog (`mt_pending <= 1`) AND in cloud mode only for genuinely
                        // short/ambiguous clauses, slashing redundant API traffic by ~80%!
                        let n = win.len();
                        let no_backlog = mt_pending.load(Ordering::Acquire) <= 1;
                        if no_backlog
                            && n >= 2
                            && is_substantive_clause(&job.segment.source_text, 4, 2)
                        {
                            let target_idx = n - 2;
                            let target = &win[target_idx];
                            if !target.translated_text.is_empty()
                                && target.revision_kind != RevisionKind::Manual
                                && is_substantive_clause(&target.source_text, 4, 2)
                                && (!is_cloud_mt || needs_contextual_lookback(&target.source_text))
                            {
                                let before_start = target_idx.saturating_sub(1);
                                let before = (before_start..target_idx)
                                    .map(|i| win[i].source_text.clone())
                                    .collect();
                                let after = vec![win[n - 1].source_text.clone()];
                                Some((target.clone(), LookbackTranslationContext { before, after }))
                            } else {
                                None
                            }
                        } else {
                            None
                        }
                    };

                    if let Some(lb) = lookback_candidate {
                        let _ = lookback_tx.try_send(lb);
                    }
                }
                Err(e) => {
                    metrics.final_mt_err.fetch_add(1, Ordering::Relaxed);
                    error!(
                        "[FINAL_MT_ERR] seg=#{} w={} queue_ms={} total_ms={} e2e_ms={} err={}",
                        job.segment.id, worker_idx, queue_wait_ms, mt_total_ms, e2e_ms, e
                    );
                    let _ = event_tx.try_send(SubtitleEvent::Error(format!(
                        "Translation failed: {e}"
                    )));
                }
            }
        }
        info!("babel-mt-worker-{} exited cleanly", worker_idx);
    }
}

/// Returns true when the text contains at least one real letter, digit, or CJK/Kana/Hangul
/// character (filters out lone punctuation artifacts like `"."`, `"..."`, `"?"`).
fn has_word_chars(text: &str) -> bool {
    text.chars().any(|c| c.is_alphanumeric())
}

/// Returns true when a cloud-translated clause actually benefits from an extra background
/// lookback LLM call (short clauses <= 40 chars or clauses containing ambiguous pronouns/polysemy).
fn needs_contextual_lookback(text: &str) -> bool {
    let trimmed = text.trim();
    if trimmed.chars().count() <= 40 {
        return true;
    }
    let lower = trimmed.to_lowercase();
    const AMBIGUOUS_EN: &[&str] = &[
        "bank", "spring", "charge", "bug", "mouse", "apple", "cold", "shot", "run",
    ];
    for w in AMBIGUOUS_EN {
        if lower
            .split(|c: char| !c.is_ascii_alphabetic())
            .any(|tok| tok == *w)
        {
            return true;
        }
    }
    const AMBIGUOUS_ZH: &[&str] = &["苹果", "充电", "银行", "春天", "老鼠"];
    AMBIGUOUS_ZH.iter().any(|w| trimmed.contains(w))
}

/// Returns true when translation should be skipped because the utterance is punctuation-only,
/// already in the target language, or pure Chinese (WITHOUT Japanese Kana or Korean Hangul)
/// when targeting Chinese.
fn should_skip_translation(source_text: &str, detected_lang: &str, target_lang: &str) -> bool {
    if !has_word_chars(source_text) {
        return true;
    }
    let has_kana = source_text.chars().any(|c| {
        ('\u{3040}'..='\u{30FF}').contains(&c) || ('\u{FF65}'..='\u{FF9F}').contains(&c)
    });
    let has_hangul = source_text
        .chars()
        .any(|c| ('\u{AC00}'..='\u{D7AF}').contains(&c));

    let target_is_zh =
        target_lang.eq_ignore_ascii_case("zh") || target_lang.eq_ignore_ascii_case("zh-cn");
    let detected_is_zh =
        detected_lang.eq_ignore_ascii_case("zh") || detected_lang.eq_ignore_ascii_case("zh-cn");
    let target_is_ja = target_lang.eq_ignore_ascii_case("ja");
    let target_is_ko = target_lang.eq_ignore_ascii_case("ko");

    // If text actually contains Japanese Kana or Korean Hangul, trust script over a mislabeled
    // `detected_lang` (e.g., short Japanese sentence accidentally tagged "zh" by ASR)!
    if has_kana {
        return target_is_ja;
    }
    if has_hangul {
        return target_is_ko;
    }

    if target_is_zh && detected_is_zh {
        return true;
    }
    if !detected_lang.is_empty() && detected_lang.eq_ignore_ascii_case(target_lang) {
        return true;
    }
    if target_is_zh
        && !detected_lang.eq_ignore_ascii_case("ja")
        && !detected_lang.eq_ignore_ascii_case("ko")
    {
        let has_cjk = source_text
            .chars()
            .any(|c| ('\u{4E00}'..='\u{9FFF}').contains(&c));
        let has_latin = source_text.chars().any(|c| c.is_ascii_alphabetic());
        if has_cjk && !has_latin {
            return true;
        }
    }
    false
}

/// Returns true once a live Draft ASR phrase has enough substance to yield a coherent live
/// simultaneous translation (~2 English words / >= 5 non-space chars, or >= 2 CJK/Kana/Hangul).
fn is_ready_for_draft_translation(text: &str) -> bool {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return false;
    }
    let cjk_like = trimmed
        .chars()
        .filter(|&c| {
            ('\u{4E00}'..='\u{9FFF}').contains(&c)
                || ('\u{3040}'..='\u{30FF}').contains(&c)
                || ('\u{AC00}'..='\u{D7AF}').contains(&c)
        })
        .count();
    if cjk_like >= 2 {
        return true;
    }
    let non_space = trimmed.chars().filter(|c| !c.is_whitespace()).count();
    let word_count = trimmed.split_whitespace().count();
    (non_space >= 5 && word_count >= 2) || non_space >= 7
}

/// Returns true when two strings differ beyond trivial case/punctuation/whitespace tweaks.
fn text_meaningfully_changed(old: &str, new: &str) -> bool {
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

fn is_substantive_clause(text: &str, min_chars: usize, min_cjk: usize) -> bool {
    let trimmed = text.trim();
    if trimmed.chars().count() >= min_chars {
        return true;
    }
    let cjk = trimmed
        .chars()
        .filter(|c| {
            ('\u{4E00}'..='\u{9FFF}').contains(c)
                || ('\u{3040}'..='\u{30FF}').contains(c)
                || ('\u{AC00}'..='\u{D7AF}').contains(c)
        })
        .count();
    cjk >= min_cjk
}

/// Strips spurious sentence-ending periods (`。` / `.`) that SenseVoice/Whisper inserts
/// when an utterance was force-split mid-sentence OR when the clause clearly ends on a
/// dangling syntactic word (e.g. `这个寄存器是允许被。`, `降低发送速度。让。`, `with the.`).
fn clean_premature_period(text: &str, was_forced_split: bool) -> String {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return String::new();
    }

    const DANGLING_ZH_ENDINGS: &[&str] = &[
        "被", "把", "让", "的", "地", "得", "在", "和", "与", "及", "给", "将", "从", "对", "向",
        "往", "为", "如", "即", "但", "而", "或", "且", "因", "虽", "若", "当", "使", "令", "由",
        "按", "据", "经", "这", "那", "其", "不", "没", "会", "要", "能", "以", "是",
        "因为", "所以", "但是", "不过", "如果", "虽然", "而且", "并且", "以及", "或者", "还是",
        "然后", "最终", "接着", "同时", "另外", "甚至", "通过", "按照", "根据", "关于", "正在",
        "可以", "能够", "允许", "主动", "几乎没有", "并没有", "比如", "例如", "叫做", "称为",
        "就是", "也就是", "也就是说", "指向", "传递", "传递给", "导致", "造成", "使得",
    ];
    const DANGLING_ZH_STARTS: &[&str] = &[
        "因为", "所以", "但是", "不过", "如果", "虽然", "而且", "并且", "或者", "以及", "然后",
        "最终", "让", "如", "即", "把", "被", "而", "但", "或", "这", "那",
    ];

    let has_cjk_period = trimmed.ends_with('。');
    let has_ascii_period = trimmed.ends_with('.') && !trimmed.ends_with("...");

    let mut working = trimmed.to_string();

    if has_cjk_period || has_ascii_period {
        let stem = working
            .strip_suffix('。')
            .or_else(|| working.strip_suffix('.'))
            .unwrap_or(&working)
            .trim_end()
            .to_string();

        if was_forced_split {
            working = stem;
        } else if has_cjk_period && DANGLING_ZH_ENDINGS.iter().any(|w| stem.ends_with(w)) {
            working = stem;
        } else if has_ascii_period {
            let last_word = stem
                .split_whitespace()
                .last()
                .unwrap_or("")
                .trim_matches(|c: char| !c.is_alphabetic())
                .to_lowercase();
            const DANGLING_EN: &[&str] = &[
                "the", "a", "an", "to", "of", "for", "with", "in", "on", "at", "by", "from",
                "and", "or", "but", "that", "which", "who", "is", "are", "was", "were", "be",
                "will", "would", "can", "could", "should", "as", "into", "about", "because",
                "if", "when", "while", "then", "so",
            ];
            if DANGLING_EN.contains(&last_word.as_str()) {
                working = stem;
            }
        }
    }

    // Repair SenseVoice's characteristic mid-clause false period right before a dangling short
    // trailing fragment (e.g. "降低硬件指令的发送速度。让" -> "降低硬件指令的发送速度，让",
    // "却是CPU可以控制的。如" -> "却是CPU可以控制的，如", "...臭打游戏的。因为游戏" -> "...，因为游戏").
    if let Some(last_p) = working.rfind('。') {
        let head = &working[..last_p];
        let tail = working[last_p + '。'.len_utf8()..].trim();
        let tail_chars = tail.chars().count();
        if !head.is_empty()
            && !tail.is_empty()
            && tail_chars <= 5
            && (DANGLING_ZH_ENDINGS.iter().any(|w| tail.ends_with(w))
                || DANGLING_ZH_STARTS.iter().any(|w| tail.starts_with(w)))
        {
            let tail_clean = tail.trim_end_matches('。');
            return format!("{head}，{tail_clean}");
        }
    }

    working
}

/// Finds the lowest-energy 80 ms window inside the trailing 2.0 s of `buf` so forced
/// splits cut between phrases/words instead of chopping a syllable or number in half,
/// returning `(segment_to_commit, overlap_tail_for_next_segment)`.
fn split_at_energy_dip(buf: &[f32], overlap_samples: usize) -> (Vec<f32>, Vec<f32>) {
    let search_tail = ((TARGET_SAMPLE_RATE as usize) * 2).min(buf.len() / 3); // up to 2000 ms
    let win = (TARGET_SAMPLE_RATE as usize) * 4 / 50; // 80 ms = 1280 samples
    if search_tail <= win * 2 {
        let ov = overlap_samples.min(buf.len());
        return (buf.to_vec(), buf[buf.len() - ov..].to_vec());
    }

    let start_idx = buf.len() - search_tail;
    let mut best_pos = buf.len() - win;
    let mut best_energy = f32::MAX;

    let mut pos = start_idx;
    while pos + win <= buf.len() {
        let e: f32 = buf[pos..pos + win].iter().map(|s| s * s).sum();
        if e < best_energy {
            best_energy = e;
            best_pos = pos + win / 2;
        }
        pos += win / 2;
    }

    let commit = buf[..best_pos].to_vec();
    let tail_start = best_pos.saturating_sub(overlap_samples / 2);
    let carry = buf[tail_start..].to_vec();
    (commit, carry)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn draft_mt_gating_and_mailbox_coalescing() {
        assert!(!is_ready_for_draft_translation("The"));
        assert!(!is_ready_for_draft_translation("Here."));
        assert!(is_ready_for_draft_translation("Before 2070 BC"));
        assert!(is_ready_for_draft_translation("英伟达游戏显卡"));
        assert!(should_skip_translation("你好世界", "zh", "zh"));
        assert!(should_skip_translation("你好世界", "auto", "zh"));
        assert!(!should_skip_translation("Before 2070 BC", "en", "zh"));
        assert!(!should_skip_translation("你好世界", "zh", "en"));

        // Regression test: Japanese sentences containing Kanji + Kana MUST NEVER be skipped
        // when translating to Chinese (even if ASR mislabeled `detected_lang` as "zh" or "auto")!
        assert!(!should_skip_translation("ベラです。元気ですか。", "ja", "zh"));
        assert!(!should_skip_translation("今日のエピソードでは？", "ja", "zh"));
        assert!(!should_skip_translation("自然な日本語。", "ja", "zh"));
        assert!(!should_skip_translation("でもじゃあ自然な日本語って何？", "ja", "zh"));
        assert!(!should_skip_translation("はい今日。", "zh", "zh"));
        assert!(!should_skip_translation("はい今日。", "auto", "zh"));
        assert!(!should_skip_translation("大丈夫", "ja", "zh"));
        assert!(should_skip_translation("ベラです。元気ですか。", "ja", "ja"));
        assert!(should_skip_translation("ベラです。元気ですか。", "zh", "ja"));
        // Korean Hangul + Hanja regression
        assert!(!should_skip_translation("안녕하세요 世界", "ko", "zh"));
        assert!(!should_skip_translation("안녕하세요 世界", "zh", "zh"));
        assert!(should_skip_translation("안녕하세요", "ko", "ko"));

        assert!(should_skip_translation(".", "en", "zh"));
        assert!(should_skip_translation("...", "ko", "zh"));
        assert!(!has_word_chars("..."));
        assert!(has_word_chars("4090"));
        assert!(needs_contextual_lookback("It crashed."));
        assert!(!needs_contextual_lookback("Welcome back everyone, today we are reviewing the brand new GPU architecture in full detail."));

        let mb = LatestDraftMailbox::new();
        mb.push(DraftMtJob {
            session_id: "s1".into(),
            segment_id: 1,
            source: AudioSourceKind::System,
            start_ms: 0,
            end_ms: 500,
            detected_lang: "en".into(),
            target_lang: "zh".into(),
            source_text: "old draft text".into(),
            context: vec![],
            created_at: Instant::now(),
        });
        mb.push(DraftMtJob {
            session_id: "s1".into(),
            segment_id: 1,
            source: AudioSourceKind::System,
            start_ms: 0,
            end_ms: 1200,
            detected_lang: "en".into(),
            target_lang: "zh".into(),
            source_text: "freshest draft text".into(),
            context: vec![],
            created_at: Instant::now(),
        });
        let got = mb.take_blocking().expect("should receive latest job");
        assert_eq!(got.source_text, "freshest draft text");
        mb.close();
        assert!(mb.take_blocking().is_none());
    }

    #[test]
    fn strips_premature_periods_on_forced_splits_and_dangling_clauses() {
        assert_eq!(
            clean_premature_period("这个寄存器是允许被。", false),
            "这个寄存器是允许被"
        );
        assert_eq!(
            clean_premature_period("根据英伟达官方白皮书，4090FP。", true),
            "根据英伟达官方白皮书，4090FP"
        );
        assert_eq!(
            clean_premature_period("降低硬件指令的发送速度。让。", false),
            "降低硬件指令的发送速度，让"
        );
        assert_eq!(
            clean_premature_period("但是data size却是CPU可以控制的。如。", false),
            "但是data size却是CPU可以控制的，如"
        );
        assert_eq!(
            clean_premature_period("不会影响我们这些臭打游戏的。因为游戏。", true),
            "不会影响我们这些臭打游戏的，因为游戏"
        );
        assert_eq!(
            clean_premature_period("The earth god held the same post for.", false),
            "The earth god held the same post for"
        );
        // Genuine complete sentences keep their periods!
        assert_eq!(
            clean_premature_period("按照32位累加按半速模式运行。", false),
            "按照32位累加按半速模式运行。"
        );
        assert_eq!(
            clean_premature_period("This is gonna be Game of the Year.", false),
            "This is gonna be Game of the Year."
        );
    }
}

fn compute_rms(samples: &[f32]) -> f32 {
    if samples.is_empty() {
        return 0.0;
    }
    let sum_sq: f32 = samples.iter().map(|s| s * s).sum();
    (sum_sq / samples.len() as f32).sqrt().clamp(0.0, 1.0)
}

/// Filters well-known Whisper silence/music hallucination phrases (e.g. phantom
/// subtitle credits) that appear when background music leaks past VAD.
fn is_whisper_hallucination(text: &str) -> bool {
    let lower = text.to_lowercase();
    const PHANTOMS: &[&str] = &[
        "字幕志愿者",
        "杨栋梁",
        "请不吝点赞",
        "订阅转发",
        "感谢观看",
        "amara.org",
        "subtitles by",
        "thank you for watching",
        "thanks for watching",
        "mbc 뉴스",
    ];
    PHANTOMS.iter().any(|p| lower.contains(p))
}
