use crate::clock::SampleClock;
use parking_lot::Mutex;
use std::collections::VecDeque;

/// Dual-layer Acoustic Echo Suppression (AEC) + Text-level Echo Deduplication,
/// inspired by TeamSpeak / Discord / WebRTC AEC3 for simultaneous System + Mic capture.
///
/// Layer 1 (Acoustic): Uses the live System audio stream as the far-end reference
/// signal. While System audio is actively playing (accounting for 20-320 ms speaker-
/// to-mic acoustic delay and room reverb), microphone frames whose energy falls within
/// the expected acoustic bleed envelope are attenuated/suppressed before VAD, ASR, and
/// WAV recording mix.
///
/// Layer 2 (Text-level): Even if loud speaker playback partially leaks past the
/// acoustic gate, any Microphone transcript arriving within ±4.5 s of a System
/// transcript with high normalized overlap is detected as speaker bleed and dropped.
pub struct EchoGuard {
    enabled: bool,
    /// Far-end (System) recent frame RMS peaks: (end_sample, rms).
    far_end_peaks: Mutex<VecDeque<(u64, f32)>>,
    /// Recent finalized System transcripts: (timestamp_ms, normalized_text).
    recent_system_texts: Mutex<VecDeque<(u64, String)>>,
    /// Acoustic bleed ratio threshold (mic_rms <= sys_peak * ratio -> echo bleed).
    bleed_ratio: f32,
}

impl EchoGuard {
    pub fn new(enabled: bool) -> Self {
        Self {
            enabled,
            far_end_peaks: Mutex::new(VecDeque::with_capacity(64)),
            recent_system_texts: Mutex::new(VecDeque::with_capacity(16)),
            bleed_ratio: 1.45,
        }
    }

    /// Record a System (far-end) audio chunk's energy into the 350 ms reference window.
    pub fn feed_system_reference(&self, end_sample: u64, samples_16k: &[f32]) {
        if !self.enabled || samples_16k.is_empty() {
            return;
        }
        let rms = rms_f32(samples_16k);
        let window_samples = SampleClock::ms_to_samples(350);
        let mut q = self.far_end_peaks.lock();
        q.push_back((end_sample, rms));
        while let Some(&(ts, _)) = q.front() {
            if end_sample.saturating_sub(ts) > window_samples {
                q.pop_front();
            } else {
                break;
            }
        }
    }

    /// Filter a Microphone (near-end) chunk against recent System far-end energy.
    /// Returns `(filtered_samples, was_echo_suppressed)`.
    pub fn filter_mic_chunk(&self, start_sample: u64, samples_16k: &[f32]) -> (Vec<f32>, bool) {
        if !self.enabled || samples_16k.is_empty() {
            return (samples_16k.to_vec(), false);
        }

        let window_samples = SampleClock::ms_to_samples(350);
        let max_sys_rms = {
            let q = self.far_end_peaks.lock();
            q.iter()
                .filter(|&&(ts, _)| start_sample.saturating_sub(ts) <= window_samples)
                .map(|&(_, r)| r)
                .fold(0.0f32, f32::max)
        };

        // Only engage echo suppression when System speaker is actually producing sound.
        if max_sys_rms < 0.006 {
            return (samples_16k.to_vec(), false);
        }

        let mic_rms = rms_f32(samples_16k);
        if mic_rms <= max_sys_rms * self.bleed_ratio {
            // Speaker bleed detected: suppress before VAD/ASR and WAV recorder mix.
            return (vec![0.0; samples_16k.len()], true);
        }

        // Near-end speaker is significantly louder than far-end bleed (double-talk):
        // gently duck residual bleed floor while preserving the user's voice.
        let gain = ((mic_rms - max_sys_rms * 0.5) / mic_rms).clamp(0.35, 1.0);
        let cleaned = samples_16k.iter().map(|&s| s * gain).collect();
        (cleaned, false)
    }

    /// Record a finalized System transcript for text-level echo deduplication.
    pub fn record_system_text(&self, timestamp_ms: u64, text: &str) {
        if !self.enabled {
            return;
        }
        let norm = normalize_text(text);
        if norm.is_empty() {
            return;
        }
        let mut q = self.recent_system_texts.lock();
        q.push_back((timestamp_ms, norm));
        while q.len() > 12 {
            q.pop_front();
        }
    }

    /// Returns `true` if `mic_text` is almost certainly speaker bleed repeating a
    /// recent System transcript within ±4.5 seconds.
    pub fn is_mic_text_echo(&self, timestamp_ms: u64, mic_text: &str) -> bool {
        if !self.enabled {
            return false;
        }
        let norm_mic = normalize_text(mic_text);
        if norm_mic.chars().count() < 2 {
            return false;
        }
        let q = self.recent_system_texts.lock();
        for (sys_ts, norm_sys) in q.iter() {
            if timestamp_ms.abs_diff(*sys_ts) > 4_500 {
                continue;
            }
            if overlap_ratio(&norm_mic, norm_sys) >= 0.50 {
                return true;
            }
        }
        false
    }
}

fn rms_f32(samples: &[f32]) -> f32 {
    if samples.is_empty() {
        return 0.0;
    }
    let sum: f32 = samples.iter().map(|s| s * s).sum();
    (sum / samples.len() as f32).sqrt()
}

fn normalize_text(s: &str) -> String {
    s.chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(|c| c.to_lowercase())
        .collect()
}

/// Computes normalized character-bigram Dice/containment similarity in [0.0, 1.0].
fn overlap_ratio(a: &str, b: &str) -> f32 {
    if a.is_empty() || b.is_empty() {
        return 0.0;
    }
    if b.contains(a) || a.contains(b) {
        return 1.0;
    }
    let ca: Vec<char> = a.chars().collect();
    let cb: Vec<char> = b.chars().collect();
    if ca.len() < 2 || cb.len() < 2 {
        return if ca == cb { 1.0 } else { 0.0 };
    }
    let bigrams_a: Vec<(char, char)> = ca.windows(2).map(|w| (w[0], w[1])).collect();
    let bigrams_b: Vec<(char, char)> = cb.windows(2).map(|w| (w[0], w[1])).collect();
    let mut hits = 0usize;
    for bg in &bigrams_a {
        if bigrams_b.contains(bg) {
            hits += 1;
        }
    }
    hits as f32 / bigrams_a.len().min(bigrams_b.len()).max(1) as f32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn suppresses_speaker_bleed_and_preserves_loud_voice() {
        let aec = EchoGuard::new(true);
        // System plays at RMS ~0.2
        aec.feed_system_reference(1600, &vec![0.2; 1600]);
        // Mic picks up speaker bleed at RMS ~0.12 -> suppressed
        let (out_bleed, suppressed) = aec.filter_mic_chunk(2000, &vec![0.12; 1600]);
        assert!(suppressed);
        assert_eq!(out_bleed[0], 0.0);

        // User speaks loudly into mic at RMS ~0.6 -> preserved
        let (out_voice, suppressed_voice) = aec.filter_mic_chunk(2000, &vec![0.6; 1600]);
        assert!(!suppressed_voice);
        assert!(out_voice[0] > 0.2);
    }

    #[test]
    fn detects_text_level_echo() {
        let aec = EchoGuard::new(true);
        aec.record_system_text(10_000, "Hello everyone, welcome to BabelFloat.");
        assert!(aec.is_mic_text_echo(11_200, "Hello everyone welcome to BabelFloat"));
        assert!(!aec.is_mic_text_echo(11_200, "我这里说一句完全不同的中文"));
    }
}
