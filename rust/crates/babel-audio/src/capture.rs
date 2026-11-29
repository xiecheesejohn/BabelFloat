use anyhow::Result;
use babel_core::{AudioCaptureMode, AudioSourceKind};
use std::sync::Arc;
use tracing::info;

#[cfg(not(target_os = "android"))]
use crate::devices::default_input_device;
#[cfg(not(target_os = "android"))]
use crate::resample::Resampler16k;
#[cfg(not(target_os = "android"))]
use anyhow::Context;
#[cfg(target_os = "windows")]
use cpal::traits::HostTrait;
#[cfg(not(target_os = "android"))]
use cpal::traits::{DeviceTrait, StreamTrait};
#[cfg(not(target_os = "android"))]
use cpal::{SampleFormat, Stream};
#[cfg(not(target_os = "android"))]
use tracing::{error, warn};

pub type AudioCallback = Arc<dyn Fn(AudioSourceKind, Vec<f32>) + Send + Sync>;

/// Manages active audio capture streams (Microphone and/or System Loopback).
///
/// - **Microphone**: Captured via `cpal` on macOS, Windows, and Linux. Defaults to the
///   OS default input device and supports selecting any specific microphone by ID.
/// - **System Audio**:
///   - On **Windows**: Captured natively via WASAPI Loopback (`default_output_device`).
///   - On **Linux**: Captured natively via PulseAudio / PipeWire monitor stream (`parec` / `pw-record`).
///   - On **macOS**: Native `ScreenCaptureKit` pushes 16kHz PCM via `babel_push_external_audio`.
///   - On **Android**: Native `AudioPlaybackCapture` + `AudioRecord` in Kotlin push 16kHz PCM via JNI.
pub struct AudioCaptureSession {
    #[cfg(not(target_os = "android"))]
    mic_stream: Option<Stream>,
    #[cfg(target_os = "windows")]
    system_stream: Option<Stream>,
    #[cfg(target_os = "linux")]
    linux_loopback: Option<linux_loopback::LinuxLoopbackStream>,
}

#[cfg(target_os = "android")]
impl AudioCaptureSession {
    pub fn start(
        mode: AudioCaptureMode,
        _selected_mic_id: Option<&str>,
        _on_audio: AudioCallback,
    ) -> Result<Self> {
        info!(
            "Android audio capture ({mode:?}) delegated to native Kotlin AudioRecord / AudioPlaybackCapture JNI bridge"
        );
        Ok(Self {})
    }

    pub fn stop(self) {}
}

#[cfg(not(target_os = "android"))]
impl AudioCaptureSession {
    pub fn start(
        mode: AudioCaptureMode,
        selected_mic_id: Option<&str>,
        on_audio: AudioCallback,
    ) -> Result<Self> {
        let mut mic_stream = None;
        #[cfg(target_os = "windows")]
        let mut system_stream = None;
        #[cfg(target_os = "linux")]
        let mut linux_loopback = None;

        if matches!(
            mode,
            AudioCaptureMode::MicrophoneOnly | AudioCaptureMode::SystemAndMicrophone
        ) {
            match Self::start_microphone(selected_mic_id, Arc::clone(&on_audio)) {
                Ok(s) => mic_stream = Some(s),
                Err(e) => {
                    if mode == AudioCaptureMode::MicrophoneOnly {
                        return Err(e);
                    }
                    warn!("Failed to start microphone stream in dual mode: {e}");
                }
            }
        }

        if matches!(
            mode,
            AudioCaptureMode::SystemOnly | AudioCaptureMode::SystemAndMicrophone
        ) {
            #[cfg(target_os = "windows")]
            {
                match Self::start_windows_wasapi_loopback(on_audio) {
                    Ok(s) => system_stream = Some(s),
                    Err(e) => warn!("Windows WASAPI loopback unavailable: {e}"),
                }
            }
            #[cfg(target_os = "linux")]
            {
                match linux_loopback::LinuxLoopbackStream::start(on_audio) {
                    Ok(s) => linux_loopback = Some(s),
                    Err(e) => warn!("Linux PulseAudio/PipeWire monitor loopback unavailable: {e}"),
                }
            }
            #[cfg(target_os = "macos")]
            {
                let _ = on_audio;
                info!("System loopback handled by macOS ScreenCaptureKit native bridge");
            }
        }

        Ok(Self {
            mic_stream,
            #[cfg(target_os = "windows")]
            system_stream,
            #[cfg(target_os = "linux")]
            linux_loopback,
        })
    }

    fn start_microphone(selected_mic_id: Option<&str>, on_audio: AudioCallback) -> Result<Stream> {
        let device = default_input_device(selected_mic_id)?;
        let dev_name = device.name().unwrap_or_else(|_| "Unknown Mic".into());
        let supported = device
            .default_input_config()
            .context("failed to query default input config")?;
        let sample_rate = supported.sample_rate().0;
        let channels = supported.channels() as usize;
        info!("Starting microphone capture: '{dev_name}' ({sample_rate}Hz, {channels}ch)");

        let stream = build_capture_stream(
            &device,
            &supported.into(),
            supported_sample_format(&device)?,
            sample_rate,
            channels,
            AudioSourceKind::Microphone,
            on_audio,
        )?;
        stream.play().context("failed to start microphone stream")?;
        Ok(stream)
    }

    #[cfg(target_os = "windows")]
    fn start_windows_wasapi_loopback(on_audio: AudioCallback) -> Result<Stream> {
        let host = cpal::default_host();
        let output_dev = host
            .default_output_device()
            .ok_or_else(|| anyhow::anyhow!("No default output device for WASAPI loopback"))?;
        let dev_name = output_dev.name().unwrap_or_else(|_| "Default Output".into());
        let supported = output_dev
            .default_output_config()
            .context("failed to query default output config for WASAPI loopback")?;
        let sample_rate = supported.sample_rate().0;
        let channels = supported.channels() as usize;
        let fmt = supported.sample_format();
        info!("Starting Windows WASAPI Loopback: '{dev_name}' ({sample_rate}Hz, {channels}ch)");

        let stream = build_capture_stream(
            &output_dev,
            &supported.into(),
            fmt,
            sample_rate,
            channels,
            AudioSourceKind::System,
            on_audio,
        )?;
        stream
            .play()
            .context("failed to start WASAPI loopback stream")?;
        Ok(stream)
    }

    pub fn stop(mut self) {
        self.mic_stream.take();
        #[cfg(target_os = "windows")]
        self.system_stream.take();
        #[cfg(target_os = "linux")]
        if let Some(lb) = self.linux_loopback.take() {
            lb.stop();
        }
    }
}

#[cfg(target_os = "linux")]
mod linux_loopback {
    use super::AudioCallback;
    use anyhow::{Context, Result};
    use babel_core::AudioSourceKind;
    use std::io::Read;
    use std::process::{Child, Command, Stdio};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::thread::{self, JoinHandle};
    use tracing::{info, warn};

    /// Captures Linux desktop system audio via PulseAudio / PipeWire (`parec` or `pw-record`)
    /// directly as 16 kHz mono f32le PCM with zero extra C linking dependencies.
    pub struct LinuxLoopbackStream {
        stop_flag: Arc<AtomicBool>,
        child: Option<Child>,
        reader: Option<JoinHandle<()>>,
    }

    impl LinuxLoopbackStream {
        pub fn start(on_audio: AudioCallback) -> Result<Self> {
            let mut child = spawn_monitor_process()?;
            let mut stdout = child
                .stdout
                .take()
                .context("failed to capture stdout of Linux loopback process")?;

            let stop_flag = Arc::new(AtomicBool::new(false));
            let stop_ref = Arc::clone(&stop_flag);
            let reader = thread::Builder::new()
                .name("babel-linux-loopback".to_string())
                .spawn(move || {
                    // 640 f32 samples = 40 ms @ 16 kHz = 2560 bytes
                    let mut raw = vec![0u8; 640 * 4];
                    let mut carry: Vec<u8> = Vec::with_capacity(8);
                    while !stop_ref.load(Ordering::Relaxed) {
                        match stdout.read(&mut raw) {
                            Ok(0) => break,
                            Ok(n) => {
                                carry.extend_from_slice(&raw[..n]);
                                let full_samples = carry.len() / 4;
                                if full_samples > 0 {
                                    let byte_len = full_samples * 4;
                                    let mut samples = Vec::with_capacity(full_samples);
                                    for chunk in carry[..byte_len].chunks_exact(4) {
                                        samples.push(f32::from_le_bytes([
                                            chunk[0], chunk[1], chunk[2], chunk[3],
                                        ]));
                                    }
                                    carry.drain(..byte_len);
                                    on_audio(AudioSourceKind::System, samples);
                                }
                            }
                            Err(e) => {
                                if !stop_ref.load(Ordering::Relaxed) {
                                    warn!("Linux loopback read error: {e}");
                                }
                                break;
                            }
                        }
                    }
                })
                .context("failed to spawn Linux loopback reader thread")?;

            Ok(Self {
                stop_flag,
                child: Some(child),
                reader: Some(reader),
            })
        }

        pub fn stop(mut self) {
            self.shutdown_inner();
        }

        fn shutdown_inner(&mut self) {
            self.stop_flag.store(true, Ordering::Relaxed);
            if let Some(mut c) = self.child.take() {
                let _ = c.kill();
                let _ = c.wait();
            }
            if let Some(h) = self.reader.take() {
                let _ = h.join();
            }
        }
    }

    impl Drop for LinuxLoopbackStream {
        fn drop(&mut self) {
            self.shutdown_inner();
        }
    }

    fn resolve_default_monitor() -> Option<String> {
        let out = Command::new("pactl")
            .arg("get-default-sink")
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .output()
            .ok()?;
        if !out.status.success() {
            return None;
        }
        let sink = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if sink.is_empty() {
            None
        } else {
            Some(format!("{sink}.monitor"))
        }
    }

    fn spawn_monitor_process() -> Result<Child> {
        // 1. Prefer `parec` (works natively on both PulseAudio AND PipeWire via pipewire-pulse).
        let monitor_dev = resolve_default_monitor().unwrap_or_else(|| "@DEFAULT_MONITOR@".into());
        if let Ok(child) = Command::new("parec")
            .args([
                "--raw",
                "--format=float32le",
                "--rate=16000",
                "--channels=1",
                "--latency-msec=40",
                "-d",
                &monitor_dev,
            ])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            info!("Started Linux system loopback via parec (device={monitor_dev})");
            return Ok(child);
        }

        // 2. Fallback to PipeWire's native `pw-record`.
        if let Ok(child) = Command::new("pw-record")
            .args([
                "--format=f32",
                "--rate=16000",
                "--channels=1",
                "-P",
                "{ stream.capture.sink=true }",
                "-",
            ])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            info!("Started Linux system loopback via pw-record");
            return Ok(child);
        }

        anyhow::bail!(
            "Neither `parec` (pulseaudio-utils / pipewire-pulse) nor `pw-record` (pipewire-audio) is available for Linux system audio loopback"
        )
    }
}

#[cfg(not(target_os = "android"))]
fn supported_sample_format(device: &cpal::Device) -> Result<SampleFormat> {
    Ok(device.default_input_config()?.sample_format())
}

#[cfg(not(target_os = "android"))]
fn build_capture_stream(
    device: &cpal::Device,
    config: &cpal::StreamConfig,
    format: SampleFormat,
    sample_rate: u32,
    channels: usize,
    source: AudioSourceKind,
    on_audio: AudioCallback,
) -> Result<Stream> {
    let err_fn = move |err| error!("audio stream error ({source:?}): {err}");
    let mut resampler = Resampler16k::new(sample_rate, channels);

    let stream = match format {
        SampleFormat::F32 => device.build_input_stream(
            config,
            move |data: &[f32], _| {
                let pcm_16k = resampler.process_interleaved(data);
                if !pcm_16k.is_empty() {
                    on_audio(source, pcm_16k);
                }
            },
            err_fn,
            None,
        )?,
        SampleFormat::I16 => device.build_input_stream(
            config,
            move |data: &[i16], _| {
                let f32_buf: Vec<f32> = data.iter().map(|&s| s as f32 / i16::MAX as f32).collect();
                let pcm_16k = resampler.process_interleaved(&f32_buf);
                if !pcm_16k.is_empty() {
                    on_audio(source, pcm_16k);
                }
            },
            err_fn,
            None,
        )?,
        SampleFormat::U16 => device.build_input_stream(
            config,
            move |data: &[u16], _| {
                let f32_buf: Vec<f32> = data
                    .iter()
                    .map(|&s| (s as f32 / u16::MAX as f32) * 2.0 - 1.0)
                    .collect();
                let pcm_16k = resampler.process_interleaved(&f32_buf);
                if !pcm_16k.is_empty() {
                    on_audio(source, pcm_16k);
                }
            },
            err_fn,
            None,
        )?,
        other => anyhow::bail!("Unsupported sample format: {other:?}"),
    };
    Ok(stream)
}
