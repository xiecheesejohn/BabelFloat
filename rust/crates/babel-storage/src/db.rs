use anyhow::{Context, Result};
use babel_core::{
    AudioCaptureMode, AudioSourceKind, RevisionKind, SegmentPersister, SessionInfo,
    SubtitleSegment, SubtitleStatus,
};
use chrono::{DateTime, Utc};
use parking_lot::Mutex;
use rusqlite::{params, Connection};
use std::path::Path;
use std::sync::Arc;

pub struct SessionStore {
    conn: Arc<Mutex<Connection>>,
}

impl SessionStore {
    pub fn open(db_path: impl AsRef<Path>) -> Result<Self> {
        if let Some(parent) = db_path.as_ref().parent() {
            std::fs::create_dir_all(parent)?;
        }
        let conn = Connection::open(db_path).context("failed to open sqlite db")?;
        conn.execute_batch(
            r#"
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;

            CREATE TABLE IF NOT EXISTS sessions (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                created_at TEXT NOT NULL,
                duration_ms INTEGER NOT NULL DEFAULT 0,
                audio_path TEXT,
                target_lang TEXT NOT NULL,
                capture_mode TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS segments (
                id INTEGER NOT NULL,
                session_id TEXT NOT NULL,
                source TEXT NOT NULL,
                start_ms INTEGER NOT NULL,
                end_ms INTEGER NOT NULL,
                detected_lang TEXT NOT NULL,
                target_lang TEXT NOT NULL,
                source_text TEXT NOT NULL,
                translated_text TEXT NOT NULL,
                status TEXT NOT NULL,
                prev_source_text TEXT,
                prev_translated_text TEXT,
                revision_count INTEGER NOT NULL DEFAULT 0,
                revision_kind TEXT NOT NULL DEFAULT '"none"',
                PRIMARY KEY (session_id, id),
                FOREIGN KEY (session_id) REFERENCES sessions(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_segments_session_time
                ON segments(session_id, start_ms);
            "#,
        )?;
        // Non-destructive schema migration for existing user SQLite databases!
        for alter in [
            "ALTER TABLE segments ADD COLUMN prev_source_text TEXT",
            "ALTER TABLE segments ADD COLUMN prev_translated_text TEXT",
            "ALTER TABLE segments ADD COLUMN revision_count INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE segments ADD COLUMN revision_kind TEXT NOT NULL DEFAULT '\"none\"'",
        ] {
            let _ = conn.execute(alter, []);
        }
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
        })
    }

    pub fn create_session(&self, session: &SessionInfo) -> Result<()> {
        let conn = self.conn.lock();
        conn.execute(
            "INSERT INTO sessions (id, title, created_at, duration_ms, audio_path, target_lang, capture_mode)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![
                session.id,
                session.title,
                session.created_at.to_rfc3339(),
                session.duration_ms as i64,
                session.audio_path,
                session.target_lang,
                serde_json::to_string(&session.capture_mode)?,
            ],
        )?;
        Ok(())
    }

    pub fn finish_session(
        &self,
        session_id: &str,
        duration_ms: u64,
        audio_path: Option<&str>,
    ) -> Result<()> {
        let conn = self.conn.lock();
        conn.execute(
            "UPDATE sessions SET duration_ms = ?1, audio_path = COALESCE(?2, audio_path) WHERE id = ?3",
            params![duration_ms as i64, audio_path, session_id],
        )?;
        Ok(())
    }

    pub fn upsert_segment_inner(&self, seg: &SubtitleSegment) -> Result<()> {
        let conn = self.conn.lock();
        conn.execute(
            "INSERT INTO segments (
                id, session_id, source, start_ms, end_ms, detected_lang, target_lang,
                source_text, translated_text, status,
                prev_source_text, prev_translated_text, revision_count, revision_kind
             )
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)
             ON CONFLICT(session_id, id) DO UPDATE SET
                end_ms = excluded.end_ms,
                detected_lang = excluded.detected_lang,
                target_lang = excluded.target_lang,
                source_text = CASE
                    WHEN segments.revision_kind = '\"manual\"' AND excluded.revision_kind != '\"manual\"' THEN segments.source_text
                    ELSE excluded.source_text
                END,
                translated_text = CASE
                    WHEN segments.revision_kind = '\"manual\"' AND excluded.revision_kind != '\"manual\"' THEN segments.translated_text
                    ELSE excluded.translated_text
                END,
                status = excluded.status,
                prev_source_text = COALESCE(excluded.prev_source_text, segments.prev_source_text),
                prev_translated_text = COALESCE(excluded.prev_translated_text, segments.prev_translated_text),
                revision_count = MAX(excluded.revision_count, segments.revision_count),
                revision_kind = CASE
                    WHEN segments.revision_kind = '\"manual\"' THEN segments.revision_kind
                    WHEN excluded.revision_kind != '\"none\"' THEN excluded.revision_kind
                    ELSE segments.revision_kind
                END",
            params![
                seg.id as i64,
                seg.session_id,
                serde_json::to_string(&seg.source)?,
                seg.start_ms as i64,
                seg.end_ms as i64,
                seg.detected_lang,
                seg.target_lang,
                seg.source_text,
                seg.translated_text,
                serde_json::to_string(&seg.status)?,
                seg.prev_source_text,
                seg.prev_translated_text,
                seg.revision_count as i64,
                serde_json::to_string(&seg.revision_kind)?,
            ],
        )?;
        Ok(())
    }

    /// Manually revise a segment's original and/or translated text, preserving previous
    /// values so the UI can display the exact before -> after retroactive diff.
    pub fn manually_revise_segment(
        &self,
        session_id: &str,
        segment_id: u64,
        new_source_text: Option<&str>,
        new_translated_text: Option<&str>,
    ) -> Result<SubtitleSegment> {
        let mut seg = self
            .get_session_segments(session_id)?
            .into_iter()
            .find(|s| s.id == segment_id)
            .ok_or_else(|| anyhow::anyhow!("Segment {segment_id} not found in {session_id}"))?;

        let mut changed = false;
        if let Some(ns) = new_source_text {
            let trimmed = ns.trim();
            if !trimmed.is_empty() && trimmed != seg.source_text {
                seg.prev_source_text = Some(seg.source_text.clone());
                seg.source_text = trimmed.to_string();
                changed = true;
            }
        }
        if let Some(nt) = new_translated_text {
            let trimmed = nt.trim();
            if trimmed != seg.translated_text {
                if !seg.translated_text.is_empty() {
                    seg.prev_translated_text = Some(seg.translated_text.clone());
                }
                seg.translated_text = trimmed.to_string();
                changed = true;
            }
        }
        if changed {
            seg.revision_count = seg.revision_count.saturating_add(1);
            seg.revision_kind = RevisionKind::Manual;
            self.upsert_segment_inner(&seg)?;
        }
        Ok(seg)
    }

    pub fn list_sessions(&self) -> Result<Vec<SessionInfo>> {
        self.search_sessions("")
    }

    /// Search sessions by title OR by any subtitle `source_text` / `translated_text` content.
    pub fn search_sessions(&self, query: &str) -> Result<Vec<SessionInfo>> {
        let conn = self.conn.lock();
        let trimmed = query.trim();
        let sql = if trimmed.is_empty() {
            "SELECT id, title, created_at, duration_ms, audio_path, target_lang, capture_mode
             FROM sessions ORDER BY created_at DESC"
        } else {
            "SELECT DISTINCT s.id, s.title, s.created_at, s.duration_ms, s.audio_path, s.target_lang, s.capture_mode
             FROM sessions s
             LEFT JOIN segments seg ON seg.session_id = s.id
             WHERE LOWER(s.title) LIKE LOWER(?1)
                OR LOWER(seg.source_text) LIKE LOWER(?1)
                OR LOWER(seg.translated_text) LIKE LOWER(?1)
             ORDER BY s.created_at DESC"
        };
        let mut stmt = conn.prepare(sql)?;
        let map_row = |row: &rusqlite::Row<'_>| -> rusqlite::Result<SessionInfo> {
            let created_str: String = row.get(2)?;
            let capture_str: String = row.get(6)?;
            let created_at = DateTime::parse_from_rfc3339(&created_str)
                .map(|dt| dt.with_timezone(&Utc))
                .unwrap_or_else(|_| Utc::now());
            let capture_mode: AudioCaptureMode =
                serde_json::from_str(&capture_str).unwrap_or_default();
            Ok(SessionInfo {
                id: row.get(0)?,
                title: row.get(1)?,
                created_at,
                duration_ms: row.get::<_, i64>(3)?.max(0) as u64,
                audio_path: row.get(4)?,
                target_lang: row.get(5)?,
                capture_mode,
            })
        };

        let mut out = Vec::new();
        if trimmed.is_empty() {
            let rows = stmt.query_map([], map_row)?;
            for r in rows {
                out.push(r?);
            }
        } else {
            let pattern = format!("%{trimmed}%");
            let rows = stmt.query_map(params![pattern], map_row)?;
            for r in rows {
                out.push(r?);
            }
        }
        Ok(out)
    }

    pub fn get_session_segments(&self, session_id: &str) -> Result<Vec<SubtitleSegment>> {
        let conn = self.conn.lock();
        let mut stmt = conn.prepare(
            "SELECT id, session_id, source, start_ms, end_ms, detected_lang, target_lang,
                    source_text, translated_text, status,
                    prev_source_text, prev_translated_text, revision_count, revision_kind
             FROM segments WHERE session_id = ?1 ORDER BY start_ms ASC, id ASC",
        )?;
        let rows = stmt.query_map(params![session_id], |row| {
            let source_str: String = row.get(2)?;
            let status_str: String = row.get(9)?;
            let rev_kind_str: String = row
                .get::<_, Option<String>>(13)?
                .unwrap_or_else(|| "\"none\"".to_string());
            let source: AudioSourceKind =
                serde_json::from_str(&source_str).unwrap_or(AudioSourceKind::System);
            let status: SubtitleStatus =
                serde_json::from_str(&status_str).unwrap_or(SubtitleStatus::Final);
            let revision_kind: RevisionKind =
                serde_json::from_str(&rev_kind_str).unwrap_or(RevisionKind::None);
            Ok(SubtitleSegment {
                id: row.get::<_, i64>(0)? as u64,
                session_id: row.get(1)?,
                source,
                start_ms: row.get::<_, i64>(3)?.max(0) as u64,
                end_ms: row.get::<_, i64>(4)?.max(0) as u64,
                detected_lang: row.get(5)?,
                target_lang: row.get(6)?,
                source_text: row.get(7)?,
                translated_text: row.get(8)?,
                status,
                prev_source_text: row.get(10)?,
                prev_translated_text: row.get(11)?,
                revision_count: row.get::<_, Option<i64>>(12)?.unwrap_or(0).max(0) as u32,
                revision_kind,
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn delete_session(&self, session_id: &str) -> Result<()> {
        let conn = self.conn.lock();
        conn.execute("DELETE FROM segments WHERE session_id = ?1", params![session_id])?;
        conn.execute("DELETE FROM sessions WHERE id = ?1", params![session_id])?;
        Ok(())
    }
}

impl SegmentPersister for SessionStore {
    fn upsert_segment(&self, segment: &SubtitleSegment) -> Result<()> {
        self.upsert_segment_inner(segment)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn migrates_legacy_db_and_preserves_retroactive_revisions() {
        let dir = std::env::temp_dir().join(format!(
            "babelfloat_db_test_{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let db_path = dir.join("test.db");

        // 1) Simulate a pre-revision legacy SQLite schema without the 4 revision columns.
        {
            let conn = Connection::open(&db_path).unwrap();
            conn.execute_batch(
                r#"
                CREATE TABLE sessions (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    duration_ms INTEGER NOT NULL DEFAULT 0,
                    audio_path TEXT,
                    target_lang TEXT NOT NULL,
                    capture_mode TEXT NOT NULL
                );
                CREATE TABLE segments (
                    id INTEGER NOT NULL,
                    session_id TEXT NOT NULL,
                    source TEXT NOT NULL,
                    start_ms INTEGER NOT NULL,
                    end_ms INTEGER NOT NULL,
                    detected_lang TEXT NOT NULL,
                    target_lang TEXT NOT NULL,
                    source_text TEXT NOT NULL,
                    translated_text TEXT NOT NULL,
                    status TEXT NOT NULL,
                    PRIMARY KEY (session_id, id)
                );
                "#,
            )
            .unwrap();
        }

        // 2) Opening with SessionStore must migrate non-destructively.
        let store = SessionStore::open(&db_path).unwrap();
        let sess = SessionInfo {
            id: "s1".into(),
            title: "Test".into(),
            created_at: Utc::now(),
            duration_ms: 5000,
            audio_path: None,
            target_lang: "zh".into(),
            capture_mode: AudioCaptureMode::SystemOnly,
        };
        store.create_session(&sess).unwrap();

        // 3) Persist an AutoLookback refined segment.
        let mut seg = SubtitleSegment {
            id: 1,
            session_id: "s1".into(),
            source: AudioSourceKind::System,
            start_ms: 0,
            end_ms: 2000,
            detected_lang: "en".into(),
            target_lang: "zh".into(),
            source_text: "Phantom Blade Zero".into(),
            translated_text: "影之刃零".into(),
            status: SubtitleStatus::Final,
            prev_source_text: Some("Phantom Play Zero".into()),
            prev_translated_text: Some("幻影游戏零".into()),
            revision_count: 2,
            revision_kind: RevisionKind::AutoLookback,
        };
        store.upsert_segment(&seg).unwrap();

        let loaded = store.get_session_segments("s1").unwrap();
        assert_eq!(loaded.len(), 1);
        assert_eq!(loaded[0].prev_source_text.as_deref(), Some("Phantom Play Zero"));
        assert_eq!(loaded[0].prev_translated_text.as_deref(), Some("幻影游戏零"));
        assert_eq!(loaded[0].revision_count, 2);
        assert_eq!(loaded[0].revision_kind, RevisionKind::AutoLookback);

        // 4) Manual user revision updates text, stores immediate previous values, marks Manual.
        let revised = store
            .manually_revise_segment("s1", 1, Some("Phantom Blade Zero!"), Some("影之刃：零"))
            .unwrap();
        assert_eq!(revised.source_text, "Phantom Blade Zero!");
        assert_eq!(revised.prev_source_text.as_deref(), Some("Phantom Blade Zero"));
        assert_eq!(revised.translated_text, "影之刃：零");
        assert_eq!(revised.prev_translated_text.as_deref(), Some("影之刃零"));
        assert_eq!(revised.revision_count, 3);
        assert_eq!(revised.revision_kind, RevisionKind::Manual);

        // 5) Late background AutoLookback upsert must NOT overwrite user's Manual edit.
        seg.translated_text = "后台迟到译文".into();
        store.upsert_segment(&seg).unwrap();
        let after = store.get_session_segments("s1").unwrap();
        assert_eq!(after[0].translated_text, "影之刃：零");
        assert_eq!(after[0].revision_kind, RevisionKind::Manual);

        let _ = std::fs::remove_dir_all(&dir);
    }
}
