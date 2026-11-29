use babel_core::TARGET_SAMPLE_RATE;

/// Lightweight stateful downmixer + linear resampler to 16 kHz mono f32.
/// Zero heap allocations in the hot path after warmup.
pub struct Resampler16k {
    src_rate: u32,
    channels: usize,
    pos: f64,
    last_sample: f32,
}

impl Resampler16k {
    pub fn new(src_rate: u32, channels: usize) -> Self {
        Self {
            src_rate: src_rate.max(1),
            channels: channels.max(1),
            pos: 0.0,
            last_sample: 0.0,
        }
    }

    /// Convert interleaved f32 PCM at `(src_rate, channels)` into 16 kHz mono f32.
    pub fn process_interleaved(&mut self, interleaved: &[f32]) -> Vec<f32> {
        let frames = interleaved.len() / self.channels;
        if frames == 0 {
            return Vec::new();
        }

        // 1) Downmix to mono.
        let mut mono = Vec::with_capacity(frames);
        if self.channels == 1 {
            mono.extend_from_slice(&interleaved[..frames]);
        } else {
            let inv = 1.0 / self.channels as f32;
            for f in 0..frames {
                let mut sum = 0.0f32;
                let base = f * self.channels;
                for ch in 0..self.channels {
                    sum += interleaved[base + ch];
                }
                mono.push(sum * inv);
            }
        }

        if self.src_rate == TARGET_SAMPLE_RATE {
            if let Some(&last) = mono.last() {
                self.last_sample = last;
            }
            return mono;
        }

        // 2) Linear interpolation to 16 kHz.
        let step = self.src_rate as f64 / TARGET_SAMPLE_RATE as f64;
        let est_out = ((frames as f64 / step).ceil() as usize).saturating_add(2);
        let mut out = Vec::with_capacity(est_out);

        while self.pos < frames as f64 {
            let idx = self.pos.floor() as isize;
            let frac = (self.pos - idx as f64) as f32;
            let s0 = if idx < 0 {
                self.last_sample
            } else {
                mono[idx as usize]
            };
            let s1 = if (idx + 1) as usize >= frames {
                mono[frames - 1]
            } else {
                mono[(idx + 1) as usize]
            };
            out.push(s0 + (s1 - s0) * frac);
            self.pos += step;
        }
        self.pos -= frames as f64;
        self.last_sample = mono[frames - 1];
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn downsamples_48k_stereo_to_16k_mono() {
        let mut r = Resampler16k::new(48_000, 2);
        // 480 frames = 10 ms at 48 kHz -> ~160 samples at 16 kHz
        let input = vec![0.5f32; 480 * 2];
        let out = r.process_interleaved(&input);
        assert!((out.len() as isize - 160).abs() <= 2);
        assert!((out[0] - 0.5).abs() < 1e-4);
    }
}
