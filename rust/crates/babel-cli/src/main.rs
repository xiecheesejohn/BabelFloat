use anyhow::{Context, Result};
use babel_bridge::BabelController;
use babel_core::{
    AudioCaptureMode, AudioSourceKind, ExportSubtitleFormat, ExportSubtitleTrack, ModelPaths,
    PipelineConfig, SubtitleEvent,
};
use std::path::PathBuf;
use std::time::{Duration, Instant};

fn default_model_paths() -> ModelPaths {
    let base = PathBuf::from("../models");
    let models_dir = if base.exists() {
        base
    } else {
        PathBuf::from("models")
    };
    let hy_mt = models_dir.join("translator/HY-MT1.5-1.8B-Q4_K_M.gguf");
    let mt_model = if hy_mt.exists() {
        hy_mt
    } else {
        models_dir.join("translator/qwen2.5-1.5b-instruct-q4_k_m.gguf")
    };
    ModelPaths {
        vad_model: models_dir.join("silero_vad.onnx"),
        asr_model: models_dir.join("sense-voice/model.int8.onnx"),
        asr_tokens: models_dir.join("sense-voice/tokens.txt"),
        whisper_model: Some(models_dir.join("whisper/ggml-large-v3-turbo-q5_0.bin")),
        mt_model,
    }
}

fn main() -> Result<()> {
    tracing_subscriber::fmt().with_env_filter("info").init();
    let args: Vec<String> = std::env::args().collect();

    let ctrl = BabelController::new(PathBuf::from("./babel_data"))?;

    if args.get(1).map(String::as_str) == Some("mics") {
        let mics = ctrl.list_microphones()?;
        println!("Available Microphones:");
        for m in mics {
            let tag = if m.is_default { " [DEFAULT]" } else { "" };
            println!("  - {}{}", m.name, tag);
        }
        return Ok(());
    }

    if args.get(1).map(String::as_str) == Some("bench-wav") {
        let wav_path = args
            .get(2)
            .context("usage: babel-cli bench-wav <16khz-mono.wav> [whisper_small|whisper_turbo|sensevoice] [target_lang]")?;
        let engine_mode = args.get(3).map(String::as_str).unwrap_or("whisper_small");
        let target_lang = args.get(4).cloned().unwrap_or_else(|| "zh".to_string());

        let mut reader = hound::WavReader::open(wav_path)?;
        let samples: Vec<f32> = reader
            .samples::<i16>()
            .map(|s| s.unwrap_or(0) as f32 / i16::MAX as f32)
            .collect();
        let total_audio_ms = (samples.len() as u64 * 1000) / 16_000;
        println!(
            "=== REAL-TIME 1.0x REPLAY BENCHMARK ({engine_mode}, {:.1}s audio -> {target_lang}) ===",
            total_audio_ms as f64 / 1000.0
        );

        let mut models = default_model_paths();
        let asr_engine = match engine_mode {
            "sensevoice" => "sensevoice".to_string(),
            "whisper_turbo" => {
                models.whisper_model = Some(
                    models
                        .vad_model
                        .parent()
                        .unwrap()
                        .join("whisper/ggml-large-v3-turbo-q5_0.bin"),
                );
                "whisper".to_string()
            }
            _ => {
                models.whisper_model = Some(
                    models
                        .vad_model
                        .parent()
                        .unwrap()
                        .join("whisper/ggml-small-q5_1.bin"),
                );
                "whisper".to_string()
            }
        };

        let cfg = PipelineConfig {
            asr_engine,
            source_lang: "auto".to_string(),
            target_lang,
            capture_mode: AudioCaptureMode::SystemOnly,
            record_audio: false,
            endpoint_silence_ms: 420,
            max_segment_ms: 7_500,
            draft_interval_ms: 300,
            models,
            ..Default::default()
        };

        let session = ctrl.start_session(cfg)?;
        let t0 = Instant::now();
        let mut first_draft_ms: std::collections::HashMap<u64, u128> = Default::default();
        let mut first_draft_mt_ms: std::collections::HashMap<u64, u128> = Default::default();
        let mut seen_final_ids: std::collections::HashSet<u64> = Default::default();
        let mut final_refine_lag_ms: Vec<i64> = Vec::new();
        let mut final_mt_lag_ms: Vec<i64> = Vec::new();
        let mut final_count = 0usize;

        // Replay at true 1.0x real-time (100ms chunks every 100ms) so timings reflect real UX!
        for (idx, chunk) in samples.chunks(1600).enumerate() {
            ctrl.push_external_audio(AudioSourceKind::System, chunk.to_vec());
            let target_elapsed = Duration::from_millis((idx as u64 + 1) * 100);
            while t0.elapsed() < target_elapsed {
                while let Some(ev) = ctrl.poll_event() {
                    if let SubtitleEvent::SegmentUpdated(seg) = ev {
                        let now_ms = t0.elapsed().as_millis();
                        if seg.status == babel_core::SubtitleStatus::Draft {
                            if !first_draft_ms.contains_key(&seg.id) {
                                first_draft_ms.insert(seg.id, now_ms);
                                let ttfd = now_ms as i64 - seg.start_ms as i64;
                                println!(
                                    "[t={:>5}ms | DRAFT  #{:<2} | TTFD={:>+4}ms] {}",
                                    now_ms, seg.id, ttfd, seg.source_text
                                );
                            }
                            if !seg.translated_text.is_empty() && !first_draft_mt_ms.contains_key(&seg.id) {
                                first_draft_mt_ms.insert(seg.id, now_ms);
                                let ttft = now_ms as i64 - seg.start_ms as i64;
                                println!(
                                    "[t={:>5}ms | LIVE_MT #{:<2} | TTFT={:>+4}ms] {}  ==>  {}",
                                    now_ms, seg.id, ttft, seg.source_text, seg.translated_text
                                );
                            }
                        } else if seen_final_ids.insert(seg.id) {
                            final_count += 1;
                            let lag = now_ms as i64 - seg.end_ms as i64;
                            final_refine_lag_ms.push(lag);
                            println!(
                                "[t={:>5}ms | FINAL  #{:<2} | dur={:>4}ms | refine_lag={:>+4}ms] ({}) {}",
                                now_ms,
                                seg.id,
                                seg.end_ms.saturating_sub(seg.start_ms),
                                lag,
                                seg.detected_lang,
                                seg.source_text
                            );
                        } else if !seg.translated_text.is_empty() {
                            let lag = now_ms as i64 - seg.end_ms as i64;
                            // Track last streaming update
                            if final_mt_lag_ms.len() < final_count {
                                final_mt_lag_ms.push(lag);
                            } else if let Some(last) = final_mt_lag_ms.last_mut() {
                                *last = lag;
                            }
                        }
                    }
                }
                std::thread::sleep(Duration::from_millis(15));
            }
        }

        // 2s trailing silence & drain
        for _ in 0..10 {
            ctrl.push_external_audio(AudioSourceKind::System, vec![0.0; 1600]);
            std::thread::sleep(Duration::from_millis(100));
        }
        let drain_end = Instant::now() + Duration::from_secs(4);
        while Instant::now() < drain_end {
            while let Some(ev) = ctrl.poll_event() {
                if let SubtitleEvent::SegmentUpdated(seg) = ev {
                    let now_ms = t0.elapsed().as_millis();
                    if seg.status == babel_core::SubtitleStatus::Final && seg.translated_text.is_empty() {
                        let lag = now_ms as i64 - seg.end_ms as i64;
                        final_refine_lag_ms.push(lag);
                        println!(
                            "[t={:>5}ms | FINAL  #{:<2} | dur={:>4}ms | refine_lag={:>+4}ms] ({}) {}",
                            now_ms,
                            seg.id,
                            seg.end_ms.saturating_sub(seg.start_ms),
                            lag,
                            seg.detected_lang,
                            seg.source_text
                        );
                    }
                }
            }
            std::thread::sleep(Duration::from_millis(30));
        }

        ctrl.stop_session()?;
        let segs = ctrl.get_session_segments(&session.id)?;
        println!("\n=== FINAL PERSISTED BILINGUAL SUBTITLES ({} segments) ===", segs.len());
        for s in &segs {
            let rev_tag = if s.revision_count > 0 {
                format!(" [REVISED:{:?} x{}]", s.revision_kind, s.revision_count)
            } else {
                String::new()
            };
            println!(
                "  #{:<2} [{:>5}..{:>5}ms] ({}){} {}",
                s.id, s.start_ms, s.end_ms, s.detected_lang, rev_tag, s.source_text
            );
            if let Some(ref prev_src) = s.prev_source_text {
                println!("       [原文回溯前] {prev_src}");
            }
            if !s.translated_text.is_empty() {
                println!("       => {}", s.translated_text);
            }
            if let Some(ref prev_tr) = s.prev_translated_text {
                println!("       [译文回溯前] {prev_tr}");
            }
        }
        if !final_refine_lag_ms.is_empty() {
            let avg_ref = final_refine_lag_ms.iter().sum::<i64>() / final_refine_lag_ms.len() as i64;
            println!(
                "\nMETRICS ({engine_mode}): segments={} | avg_pass2_refine_lag={}ms | max_pass2_refine_lag={}ms",
                segs.len(),
                avg_ref,
                final_refine_lag_ms.iter().max().copied().unwrap_or(0)
            );
        }
        return Ok(());
    }

    if args.get(1).map(String::as_str) == Some("test-wav") {
        let wav_path = args
            .get(2)
            .context("usage: babel-cli test-wav <16khz-mono.wav> [target_lang] [source_lang]")?;
        let target_lang = args.get(3).cloned().unwrap_or_else(|| "zh".to_string());
        let source_lang = args.get(4).cloned().unwrap_or_else(|| "auto".to_string());

        let mut reader = hound::WavReader::open(wav_path)?;
        let spec = reader.spec();
        println!(
            "Testing WAV: {} ({} Hz, {} ch, {} bits, src={}, dst={})",
            wav_path, spec.sample_rate, spec.channels, spec.bits_per_sample, source_lang, target_lang
        );
        let samples: Vec<f32> = reader
            .samples::<i16>()
            .map(|s| s.unwrap_or(0) as f32 / i16::MAX as f32)
            .collect();

        let cfg = PipelineConfig {
            source_lang,
            target_lang,
            capture_mode: AudioCaptureMode::SystemOnly,
            record_audio: true,
            draft_interval_ms: 1500,
            hotword_presets: vec![
                "internet".into(),
                "it".into(),
                "ai".into(),
                "finance".into(),
                "gaming".into(),
            ],
            models: default_model_paths(),
            ..Default::default()
        };
        let session = ctrl.start_session(cfg)?;

        // Feed audio in 100ms chunks (1600 samples) + 800ms trailing silence to trigger commit.
        let t0 = Instant::now();
        for chunk in samples.chunks(1600) {
            ctrl.push_external_audio(AudioSourceKind::System, chunk.to_vec());
            std::thread::sleep(Duration::from_millis(20));
        }
        for _ in 0..10 {
            ctrl.push_external_audio(AudioSourceKind::System, vec![0.0; 1600]);
            std::thread::sleep(Duration::from_millis(60));
        }

        // Wait up to 12s for Whisper Metal ASR + HY-MT1.5 Metal translation to finish.
        let wait_start = Instant::now();
        while wait_start.elapsed() < Duration::from_secs(12) {
            while let Some(ev) = ctrl.poll_event() {
                if let SubtitleEvent::SegmentUpdated(seg) = ev {
                    println!(
                        "[{:>5}ms | {:?} | {:?}] ({}) {}  ==>  {}",
                        t0.elapsed().as_millis(),
                        seg.status,
                        seg.source,
                        seg.detected_lang,
                        seg.source_text,
                        seg.translated_text
                    );
                }
            }
            std::thread::sleep(Duration::from_millis(50));
        }

        ctrl.stop_session()?;
        let srt_out = format!("./babel_data/exports/{}.srt", session.id);
        ctrl.export_subtitles(
            &session.id,
            ExportSubtitleFormat::Srt,
            ExportSubtitleTrack::BilingualTranslatedFirst,
            true,
            &srt_out,
        )?;
        println!("\n=== Exported SRT ({srt_out}) ===");
        println!("{}", std::fs::read_to_string(&srt_out)?);

        // Also verify full-text subtitle search!
        let found = ctrl.search_sessions("Twitch")?;
        println!("Full-text search('Twitch') matched {} session(s)", found.len());
        return Ok(());
    }

    let seconds: u64 = args.get(1).and_then(|s| s.parse().ok()).unwrap_or(5);

    let cfg = PipelineConfig {
        capture_mode: AudioCaptureMode::SystemAndMicrophone,
        record_audio: true,
        models: default_model_paths(),
        ..Default::default()
    };

    let session = ctrl.start_session(cfg)?;
    println!(
        "Started session {} (capturing for {}s, audio: {:?})",
        session.id, seconds, session.audio_path
    );

    let start = Instant::now();
    while start.elapsed() < Duration::from_secs(seconds) {
        while let Some(ev) = ctrl.poll_event() {
            match ev {
                SubtitleEvent::SegmentUpdated(seg) => {
                    println!(
                        "[{:?} {:?} {:>5}ms] {} => {}",
                        seg.status, seg.source, seg.start_ms, seg.source_text, seg.translated_text
                    );
                }
                SubtitleEvent::Error(e) => eprintln!("ERROR: {e}"),
                _ => {}
            }
        }
        std::thread::sleep(Duration::from_millis(50));
    }

    ctrl.stop_session()?;
    let srt_out = format!("./babel_data/exports/{}.srt", session.id);
    ctrl.export_subtitles(
        &session.id,
        ExportSubtitleFormat::Srt,
        ExportSubtitleTrack::BilingualTranslatedFirst,
        true,
        &srt_out,
    )?;
    println!("Exported SRT to {srt_out}");
    Ok(())
}
