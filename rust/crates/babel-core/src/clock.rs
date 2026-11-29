use crate::types::TARGET_SAMPLE_RATE;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;

/// Unified monotonic session clock at 16 kHz.
///
/// Both System and Microphone audio streams stamp incoming chunks against this
/// shared session clock so that dual-source subtitles and exported WAV audio
/// remain aligned to the millisecond even when ASR/MT inference lags slightly.
#[derive(Debug)]
pub struct SampleClock {
    started_at: Instant,
    max_sample: AtomicU64,
}

impl SampleClock {
    pub fn new() -> Self {
        Self {
            started_at: Instant::now(),
            max_sample: AtomicU64::new(0),
        }
    }

    /// Returns the current session sample index derived from elapsed wall time
    /// since session start, guaranteeing monotonic non-decreasing timestamps
    /// across simultaneous System + Microphone capture streams.
    pub fn now_sample(&self) -> u64 {
        let elapsed_secs = self.started_at.elapsed().as_secs_f64();
        let sample = (elapsed_secs * TARGET_SAMPLE_RATE as f64) as u64;
        self.max_sample.fetch_max(sample, Ordering::Relaxed);
        sample
    }

    pub fn advance_to(&self, end_sample: u64) {
        self.max_sample.fetch_max(end_sample, Ordering::Relaxed);
    }

    pub fn duration_ms(&self) -> u64 {
        Self::samples_to_ms(self.max_sample.load(Ordering::Relaxed))
    }

    #[inline]
    pub fn samples_to_ms(samples: u64) -> u64 {
        (samples * 1000) / TARGET_SAMPLE_RATE as u64
    }

    #[inline]
    pub fn ms_to_samples(ms: u64) -> u64 {
        (ms * TARGET_SAMPLE_RATE as u64) / 1000
    }
}

impl Default for SampleClock {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sample_ms_conversion() {
        assert_eq!(SampleClock::samples_to_ms(16_000), 1_000);
        assert_eq!(SampleClock::samples_to_ms(8_000), 500);
        assert_eq!(SampleClock::ms_to_samples(450), 7_200);
    }
}
