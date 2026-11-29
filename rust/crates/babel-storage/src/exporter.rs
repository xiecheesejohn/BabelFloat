use anyhow::Result;
use babel_core::{ExportSubtitleFormat, ExportSubtitleTrack, SubtitleSegment};
use std::fmt::Write;
use std::path::Path;

pub struct SubtitleExporter;

impl SubtitleExporter {
    pub fn render(
        segments: &[SubtitleSegment],
        format: ExportSubtitleFormat,
        track: ExportSubtitleTrack,
        include_source_tag: bool,
    ) -> String {
        match format {
            ExportSubtitleFormat::Srt => Self::render_srt(segments, track, include_source_tag),
            ExportSubtitleFormat::Vtt => Self::render_vtt(segments, track, include_source_tag),
            ExportSubtitleFormat::Markdown => {
                Self::render_markdown(segments, track, include_source_tag)
            }
            ExportSubtitleFormat::Txt => Self::render_txt(segments, track, include_source_tag),
        }
    }

    pub fn export_to_file(
        segments: &[SubtitleSegment],
        format: ExportSubtitleFormat,
        track: ExportSubtitleTrack,
        include_source_tag: bool,
        dst_path: impl AsRef<Path>,
    ) -> Result<()> {
        if let Some(parent) = dst_path.as_ref().parent() {
            std::fs::create_dir_all(parent)?;
        }
        let content = Self::render(segments, format, track, include_source_tag);
        std::fs::write(dst_path, content)?;
        Ok(())
    }

    fn format_body(
        seg: &SubtitleSegment,
        track: ExportSubtitleTrack,
        include_source_tag: bool,
    ) -> String {
        let prefix = if include_source_tag {
            format!("[{}] ", seg.source.label_zh())
        } else {
            String::new()
        };
        let src = seg.source_text.trim();
        let tr = seg.translated_text.trim();

        let same_text = tr.is_empty() || tr == src;

        match track {
            ExportSubtitleTrack::BilingualTranslatedFirst => {
                if same_text {
                    format!("{prefix}{src}")
                } else {
                    format!("{prefix}{tr}\n{src}")
                }
            }
            ExportSubtitleTrack::BilingualSourceFirst => {
                if same_text {
                    format!("{prefix}{src}")
                } else {
                    format!("{prefix}{src}\n{tr}")
                }
            }
            ExportSubtitleTrack::TranslatedOnly => {
                if same_text {
                    format!("{prefix}{src}")
                } else {
                    format!("{prefix}{tr}")
                }
            }
            ExportSubtitleTrack::SourceOnly => format!("{prefix}{src}"),
        }
    }

    fn render_srt(
        segments: &[SubtitleSegment],
        track: ExportSubtitleTrack,
        include_source_tag: bool,
    ) -> String {
        let mut out = String::new();
        for (i, seg) in segments.iter().enumerate() {
            let _ = writeln!(out, "{}", i + 1);
            let _ = writeln!(
                out,
                "{} --> {}",
                format_ts_srt(seg.start_ms),
                format_ts_srt(seg.end_ms.max(seg.start_ms + 100))
            );
            let _ = writeln!(out, "{}", Self::format_body(seg, track, include_source_tag));
            out.push('\n');
        }
        out
    }

    fn render_vtt(
        segments: &[SubtitleSegment],
        track: ExportSubtitleTrack,
        include_source_tag: bool,
    ) -> String {
        let mut out = String::from("WEBVTT\n\n");
        for seg in segments {
            let _ = writeln!(
                out,
                "{} --> {}",
                format_ts_vtt(seg.start_ms),
                format_ts_vtt(seg.end_ms.max(seg.start_ms + 100))
            );
            let _ = writeln!(out, "{}", Self::format_body(seg, track, include_source_tag));
            out.push('\n');
        }
        out
    }

    fn render_markdown(
        segments: &[SubtitleSegment],
        track: ExportSubtitleTrack,
        include_source_tag: bool,
    ) -> String {
        let mut out = String::from("# BabelFloat 字幕导出\n\n");
        for seg in segments {
            let ts = format_ts_short(seg.start_ms);
            let body = Self::format_body(seg, track, include_source_tag).replace('\n', "  \n  ");
            let _ = writeln!(out, "- **`[{ts}]`** {body}");
        }
        out
    }

    fn render_txt(
        segments: &[SubtitleSegment],
        track: ExportSubtitleTrack,
        include_source_tag: bool,
    ) -> String {
        let mut out = String::new();
        for seg in segments {
            let ts = format_ts_short(seg.start_ms);
            let body = Self::format_body(seg, track, include_source_tag).replace('\n', " | ");
            let _ = writeln!(out, "[{ts}] {body}");
        }
        out
    }
}

fn format_ts_srt(ms: u64) -> String {
    let h = ms / 3_600_000;
    let m = (ms % 3_600_000) / 60_000;
    let s = (ms % 60_000) / 1_000;
    let rem = ms % 1_000;
    format!("{h:02}:{m:02}:{s:02},{rem:03}")
}

fn format_ts_vtt(ms: u64) -> String {
    let h = ms / 3_600_000;
    let m = (ms % 3_600_000) / 60_000;
    let s = (ms % 60_000) / 1_000;
    let rem = ms % 1_000;
    format!("{h:02}:{m:02}:{s:02}.{rem:03}")
}

fn format_ts_short(ms: u64) -> String {
    let m = ms / 60_000;
    let s = (ms % 60_000) / 1_000;
    format!("{m:02}:{s:02}")
}

#[cfg(test)]
mod tests {
    use super::*;
    use babel_core::{AudioSourceKind, SubtitleStatus};

    #[test]
    fn srt_bilingual_export_format() {
        let segs = vec![SubtitleSegment {
            id: 1,
            session_id: "s1".into(),
            source: AudioSourceKind::System,
            start_ms: 1200,
            end_ms: 3450,
            detected_lang: "en".into(),
            target_lang: "zh".into(),
            source_text: "Hello world".into(),
            translated_text: "你好世界".into(),
            status: SubtitleStatus::Final,
            prev_source_text: None,
            prev_translated_text: None,
            revision_count: 0,
            revision_kind: babel_core::RevisionKind::None,
        }];
        let srt = SubtitleExporter::render(
            &segs,
            ExportSubtitleFormat::Srt,
            ExportSubtitleTrack::BilingualTranslatedFirst,
            true,
        );
        assert!(srt.contains("00:00:01,200 --> 00:00:03,450"));
        assert!(srt.contains("[系统] 你好世界\nHello world"));
    }
}
