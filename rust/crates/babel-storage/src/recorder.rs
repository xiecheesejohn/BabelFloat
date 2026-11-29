use anyhow::{Context, Result};
use babel_core::{AudioRecorderSink, AudioSourceKind, TARGET_SAMPLE_RATE};
use crossbeam_channel::{bounded, Sender};
use hound::{SampleFormat, WavSpec, WavWriter};
use parking_lot::Mutex;
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::thread::{self, JoinHandle};
use tracing::error;

enum RecordCmd {
    Audio {
        _source: AudioSourceKind,
        start_sample: u64,
        samples: Vec<f32>,
    },
    Finish,
}

/// Real-time dual-source (System + Microphone) WAV recorder.
///
/// Mixes simultaneous System and Microphone audio streams onto a unified 16 kHz
/// timeline using a small jitter/mix window (250 ms) with soft clipping so the
/// exported WAV matches the exact millisecond timestamps of exported subtitles.
pub struct WavSessionRecorder {
    tx: Sender<RecordCmd>,
    path: PathBuf,
    worker: Mutex<Option<JoinHandle<Result<()>>>>,
}

impl WavSessionRecorder {
    pub fn start(output_wav_path: impl AsRef<Path>) -> Result<Self> {
        let path = output_wav_path.as_ref().to_path_buf();
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }

        let spec = WavSpec {
            channels: 1,
            sample_rate: TARGET_SAMPLE_RATE,
            bits_per_sample: 16,
            sample_format: SampleFormat::Int,
        };
        let writer = WavWriter::create(&path, spec).context("failed to create wav file")?;

        let (tx, rx) = bounded::<RecordCmd>(512);
        let worker_path = path.clone();
        let handle = thread::Builder::new()
            .name("babel-wav-recorder".to_string())
            .spawn(move || -> Result<()> {
                let mut writer = writer;
                let mut written_cursor: u64 = 0;
                // Sparse timeline accumulator keyed by sample index -> summed f32 amplitude.
                // Flushed in 250 ms blocks to absorb slight arrival skew between System & Mic.
                let mut mix_buf: BTreeMap<u64, f32> = BTreeMap::new();
                let flush_lag_samples: u64 = (TARGET_SAMPLE_RATE as u64) / 4; // 250 ms
                let mut max_seen_sample: u64 = 0;

                let flush_until = |target_sample: u64,
                                   written_cursor: &mut u64,
                                   mix_buf: &mut BTreeMap<u64, f32>,
                                   writer: &mut WavWriter<std::io::BufWriter<std::fs::File>>|
                 -> Result<()> {
                    while *written_cursor < target_sample {
                        let mixed = mix_buf.remove(written_cursor).unwrap_or(0.0);
                        // Soft clip to avoid harsh digital clipping when both System & Mic peak.
                        let soft = mixed.tanh();
                        let pcm = (soft * i16::MAX as f32).clamp(i16::MIN as f32, i16::MAX as f32)
                            as i16;
                        writer.write_sample(pcm)?;
                        *written_cursor += 1;
                    }
                    Ok(())
                };

                while let Ok(cmd) = rx.recv() {
                    match cmd {
                        RecordCmd::Audio {
                            _source: _,
                            start_sample,
                            samples,
                        } => {
                            let base = start_sample.max(written_cursor);
                            for (i, &s) in samples.iter().enumerate() {
                                let idx = base + i as u64;
                                *mix_buf.entry(idx).or_insert(0.0) += s;
                            }
                            let end = base + samples.len() as u64;
                            if end > max_seen_sample {
                                max_seen_sample = end;
                            }
                            if max_seen_sample > flush_lag_samples {
                                let safe_target = max_seen_sample - flush_lag_samples;
                                if let Err(e) = flush_until(
                                    safe_target,
                                    &mut written_cursor,
                                    &mut mix_buf,
                                    &mut writer,
                                ) {
                                    error!("wav write error ({:?}): {e}", worker_path);
                                }
                            }
                        }
                        RecordCmd::Finish => break,
                    }
                }

                flush_until(max_seen_sample, &mut written_cursor, &mut mix_buf, &mut writer)?;
                writer.finalize()?;
                Ok(())
            })
            .context("failed to spawn wav recorder thread")?;

        Ok(Self {
            tx,
            path,
            worker: Mutex::new(Some(handle)),
        })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Export a recorded WAV file to a user-chosen destination path.
    pub fn export_wav(src_path: impl AsRef<Path>, dst_path: impl AsRef<Path>) -> Result<PathBuf> {
        if let Some(parent) = dst_path.as_ref().parent() {
            std::fs::create_dir_all(parent)?;
        }
        std::fs::copy(&src_path, &dst_path).with_context(|| {
            format!(
                "failed to export recording from {:?} to {:?}",
                src_path.as_ref(),
                dst_path.as_ref()
            )
        })?;
        Ok(dst_path.as_ref().to_path_buf())
    }
}

impl AudioRecorderSink for WavSessionRecorder {
    fn push_audio(&self, source: AudioSourceKind, start_sample: u64, samples_16k: &[f32]) {
        let _ = self.tx.try_send(RecordCmd::Audio {
            _source: source,
            start_sample,
            samples: samples_16k.to_vec(),
        });
    }

    fn finish(&self) -> Result<Option<String>> {
        let _ = self.tx.send(RecordCmd::Finish);
        if let Some(handle) = self.worker.lock().take() {
            match handle.join() {
                Ok(res) => res?,
                Err(_) => anyhow::bail!("wav recorder thread panicked"),
            }
        }
        Ok(Some(self.path.to_string_lossy().into_owned()))
    }
}
