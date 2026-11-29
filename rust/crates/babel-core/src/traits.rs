use crate::types::{AudioSourceKind, SubtitleSegment};
use anyhow::Result;

#[derive(Debug, Clone)]
pub struct AsrResult {
    pub text: String,
    pub detected_lang: String,
}

/// Stateful Voice Activity Detector operating on 16kHz f32 PCM frames.
/// Each audio source (System vs Microphone) gets its own independent instance
/// so neural RNN states (e.g., Silero VAD v5) never bleed across channels.
pub trait VadDetector: Send + Sync {
    /// Feed 16kHz f32 samples and return speech probability in [0.0, 1.0].
    fn speech_probability(&self, samples_16k: &[f32]) -> Result<f32>;

    /// Threshold above which a frame is considered speech.
    fn threshold(&self) -> f32 {
        0.45
    }

    /// Reset internal RNN / smoothing state (e.g., on pause or stream restart).
    fn reset(&self) {}
}

/// Local Automatic Speech Recognition engine (e.g., SenseVoice CPU or Whisper Metal).
pub trait AsrRecognizer: Send + Sync {
    fn transcribe(&self, samples_16k: &[f32]) -> Result<AsrResult> {
        self.transcribe_with_context(samples_16k, None, None)
    }

    /// Transcribe with an optional rolling context snippet from prior finalized
    /// sentences AND an optional soft language hint from Pass-1 / recent dialogue
    /// (prevents short Chinese utterances from flipping to English when English
    /// hotwords are enabled).
    fn transcribe_with_context(
        &self,
        samples_16k: &[f32],
        context_hint: Option<&str>,
        lang_hint: Option<&str>,
    ) -> Result<AsrResult>;
}

/// Bidirectional semantic lookback context for refining an earlier translation
/// once downstream sentences arrive (disambiguating polysemy, split clauses,
/// pronouns, and terminology across neighboring lines).
#[derive(Debug, Clone, Default)]
pub struct LookbackTranslationContext {
    /// Preceding source lines (oldest -> newest, e.g. #N-2, #N-1).
    pub before: Vec<String>,
    /// Following source lines (oldest -> newest, e.g. #N+1, #N+2).
    pub after: Vec<String>,
}

/// Local Machine Translation engine (e.g., llama.cpp GGUF HY-MT1.5 / Qwen).
pub trait Translator: Send + Sync {
    /// Translate `source_text` into `target_lang`, using recent `context` lines
    /// via contextual attention to preserve terminology and resolve ambiguities.
    /// `on_token` is invoked incrementally for streaming UI updates.
    fn translate_streaming(
        &self,
        source_text: &str,
        source_lang: &str,
        target_lang: &str,
        context: &[String],
        on_token: &mut dyn FnMut(&str),
    ) -> Result<String>;

    /// Retroactively refine a segment's translation using BOTH preceding (`before`)
    /// and following (`after`) context lines to resolve semantic ambiguities,
    /// pronouns, polysemous words, and mid-sentence VAD splits.
    fn refine_translation_with_context(
        &self,
        source_text: &str,
        source_lang: &str,
        target_lang: &str,
        lookback: &LookbackTranslationContext,
    ) -> Result<String> {
        let mut ctx = lookback.before.clone();
        ctx.extend(lookback.after.iter().cloned());
        self.translate_streaming(source_text, source_lang, target_lang, &ctx, &mut |_| {})
    }

    /// Updates active domain/slang preset IDs (e.g. `["livestream_memes", "gaming"]`) so the
    /// translator can apply zero-overhead selective slang glossary hints when memes appear.
    fn set_hotword_presets(&self, _presets: &[String]) {}
}

/// Hook for recording dual-source audio to disk.
pub trait AudioRecorderSink: Send + Sync {
    fn push_audio(&self, source: AudioSourceKind, start_sample: u64, samples_16k: &[f32]);
    fn finish(&self) -> Result<Option<String>>;
}

/// Hook for persisting finalized subtitle segments to SQLite.
pub trait SegmentPersister: Send + Sync {
    fn upsert_segment(&self, segment: &SubtitleSegment) -> Result<()>;
}
