use crate::devices::default_input_device;
use crate::resample::Resampler16k;
use anyhow::{Context, Result};
use babel_core::{AudioCaptureMode, AudioSourceKind};
#[cfg(target_os = "windows")]
use cpal::traits::HostTrait;
use cpal::traits::{DeviceTrait, StreamTrait};
use cpal::{SampleFormat, Stream};
use std::sync::Arc;
use tracing::{error, info, warn};

pub type AudioCallback = Arc<dyn Fn(AudioSourceKind, Vec<f32>) + Send + Sync>;

/// Manages active desktop audio capture streams (Microphone and/or System Loopback).
///
/// - **Microphone**: Captured via `cpal` on macOS, Windows, and Linux. Defaults to the
///   OS default input device and supports selecting any specific microphone by ID.
/// - **System Audio**:
///   - On **Windows**: Captured natively via WASAPI Loopback (`default_output_device`).
///   - On **macOS**: Native `ScreenCaptureKit` in the Flutter macOS Runner pushes PCM
///     into `PipelineHandle::push_audio(AudioSourceKind::System, ...)` directly.
///   - On **Android**: Native `AudioPlaybackCapture` + `AudioRecord` push PCM via FFI/JNI.
pub struct AudioCaptureSession {
    mic_stream: Option<Stream>,
    system_stream: Option<Stream>,
}

// `cpal::Stream` is !Send on some platforms (e.g. macOS CoreAudio wrapper), so keep
// AudioCaptureSession owned on the controller thread or wrap cleanly.
impl AudioCaptureSession {
    pub fn start(
        mode: AudioCaptureMode,
        selected_mic_id: Option<&str>,
        on_audio: AudioCallback,
    ) -> Result<Self> {
        let mut mic_stream = None;
        let mut system_stream = None;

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
            match Self::start_system_loopback(on_audio) {
                Ok(Some(s)) => system_stream = Some(s),
                Ok(None) => {
                    info!("System loopback handled by platform native bridge (ScreenCaptureKit / Android MediaProjection)");
                }
                Err(e) => {
                    warn!("Native cpal system loopback unavailable: {e}");
                }
            }
        }

        Ok(Self {
            mic_stream,
            system_stream,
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
    fn start_system_loopback(on_audio: AudioCallback) -> Result<Option<Stream>> {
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
        Ok(Some(stream))
    }

    #[cfg(not(target_os = "windows"))]
    fn start_system_loopback(_on_audio: AudioCallback) -> Result<Option<Stream>> {
        // On macOS 13+, ScreenCaptureKit in the Swift Runner captures system audio natively
        // without virtual audio drivers and pushes frames into `babel_push_external_audio`.
        // On Android 10+, AudioPlaybackCapture in Kotlin pushes frames the same way.
        Ok(None)
    }

    pub fn stop(mut self) {
        self.mic_stream.take();
        self.system_stream.take();
    }
}

fn supported_sample_format(device: &cpal::Device) -> Result<SampleFormat> {
    Ok(device.default_input_config()?.sample_format())
}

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
