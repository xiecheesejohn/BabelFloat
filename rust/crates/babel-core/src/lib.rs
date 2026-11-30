pub mod aec;
pub mod clock;
pub mod hotwords;
pub mod pipeline;
pub mod traits;
pub mod types;

pub use aec::EchoGuard;
pub use clock::SampleClock;
pub use hotwords::{
    build_whisper_initial_prompt, match_slang_glossary_hints, repair_domain_asr_typos,
    HotwordPreset, PRESET_HOTWORDS,
};
pub use pipeline::{BabelPipeline, PipelineHandle};
pub use traits::{
    AsrRecognizer, AsrResult, AudioRecorderSink, LookbackTranslationContext, SegmentPersister,
    Translator, VadDetector,
};
pub use types::*;
