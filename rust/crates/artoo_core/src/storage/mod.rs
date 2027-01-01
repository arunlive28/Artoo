//! Persistent SQLite WAL + FTS5 transcript storage for Artoo.
//!
//! Full conversation transcripts live on disk completely decoupled from the
//! trimmed context window sent to the model. Agents search older history via
//! `search_transcript` (FTS5 BM25) and `read_transcript_range`.

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use chrono::Utc;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use thiserror::Error;
use uuid::Uuid;

use crate::AgentMode;

#[derive(Debug, Error)]
pub enum StorageError {
    #[error("SQLite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("Serialization error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("IO error: {0}")]
    Io(#[from] std::io::Error),
    #[error("Session not found: {0}")]
    NotFound(String),
    #[error("Storage mutex poisoned")]
    LockPoisoned,
}

pub type StorageResult<T> = Result<T, StorageError>;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SessionRecord {
    pub id: String,
    pub title: String,
    pub mode: AgentMode,
    pub workspace_path: Option<String>,
    pub system_prompt_id: Option<String>,
    pub provider_profile_id: Option<String>,
    pub message_count: i64,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MessageRecord {
    pub seq: i64,
    pub session_id: String,
    pub role: String,
    pub content: String,
    pub reasoning_content: Option<String>,
    pub tool_calls_json: Option<String>,
    pub tool_call_id: Option<String>,
    pub token_estimate: i64,
    pub pinned: bool,
    pub created_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NewMessage {
    pub role: String,
    pub content: String,
    pub reasoning_content: Option<String>,
    pub tool_calls_json: Option<String>,
    pub tool_call_id: Option<String>,
    pub token_estimate: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CompactionRecord {
    pub id: String,
    pub session_id: String,
    pub start_seq: i64,
    pub end_seq: i64,
    pub summary_text: String,
    pub tokens_before: i64,
    pub tokens_after: i64,
    pub model_used: String,
    pub created_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TranscriptSearchHit {
    pub session_id: String,
    pub session_title: String,
    pub seq: i64,
    pub role: String,
    pub snippet: String,
    pub rank: f64,
    /// `"keyword"`, `"semantic"`, or `"hybrid"` (RRF fused).
    pub match_source: String,
    pub created_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProviderProfile {
    pub id: String,
    pub name: String,
    pub base_url: String,
    pub api_key: String,
    pub model: String,
    pub compaction_model: Option<String>,
    pub embedding_model: Option<String>,
    pub context_window_tokens: u32,
    pub max_output_tokens: u32,
    pub temperature: f32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SystemPromptPreset {
    pub id: String,
    pub name: String,
    pub content: String,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SessionSnapshot {
    pub version: u32,
    pub session: SessionRecord,
    pub messages: Vec<MessageRecord>,
    pub compactions: Vec<CompactionRecord>,
}

/// Thread-safe handle to the SQLite transcript database.
#[derive(Clone)]
pub struct TranscriptStore {
    conn: Arc<Mutex<Connection>>,
    db_path: PathBuf,
}

impl TranscriptStore {
    /// Returns the portable Artoo directory next to the executable (or next to
    /// `$APPIMAGE` when running as an AppImage) if present or writable, falling
    /// back to the OS app data directory (`~/.local/share/artoo`).
    pub fn portable_data_dir() -> PathBuf {
        if let Some(explicit) = std::env::var_os("ARTOO_DATA_DIR") {
            let p = PathBuf::from(explicit);
            if !p.as_os_str().is_empty() {
                return p;
            }
        }
        let exe_dir = std::env::var_os("APPIMAGE")
            .map(PathBuf::from)
            .and_then(|p| p.parent().map(Path::to_path_buf))
            .or_else(|| {
                std::env::current_exe()
                    .ok()
                    .and_then(|p| p.parent().map(Path::to_path_buf))
            });

        if let Some(dir) = exe_dir {
            let local_data = dir.join("artoo_data");
            let plain_data = dir.join("data");
            if local_data.join("transcripts.db").exists() {
                return local_data;
            }
            if plain_data.join("transcripts.db").exists() {
                return plain_data;
            }
            if local_data.is_dir() || dir.join("portable").exists() {
                return local_data;
            }
            // If no legacy home DB exists yet and binary folder is writable, go portable!
            let home_db = dirs::data_local_dir()
                .unwrap_or_else(|| PathBuf::from("."))
                .join("artoo")
                .join("transcripts.db");
            if !home_db.exists() {
                let probe = dir.join(".artoo_write_probe");
                if std::fs::write(&probe, b"").is_ok() {
                    let _ = std::fs::remove_file(&probe);
                    return local_data;
                }
            }
        }

        let base = dirs::data_local_dir().unwrap_or_else(|| PathBuf::from("."));
        base.join("artoo")
    }

    /// Returns the default DB path (portable folder first, then `~/.local/share/artoo/transcripts.db`).
    pub fn default_db_path() -> PathBuf {
        Self::portable_data_dir().join("transcripts.db")
    }

    /// Returns the portable skills directory (`<data_dir>/skills`).
    pub fn skills_dir() -> PathBuf {
        Self::portable_data_dir().join("skills")
    }

    pub fn open_default() -> StorageResult<Self> {
        Self::open(Self::default_db_path())
    }

    pub fn open(path: impl AsRef<Path>) -> StorageResult<Self> {
        let db_path = path.as_ref().to_path_buf();
        if let Some(parent) = db_path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }
        let conn = Connection::open(&db_path)?;
        let store = Self {
            conn: Arc::new(Mutex::new(conn)),
            db_path,
        };
        store.init_schema()?;
        Ok(store)
    }

    pub fn open_in_memory() -> StorageResult<Self> {
        let conn = Connection::open_in_memory()?;
        let store = Self {
            conn: Arc::new(Mutex::new(conn)),
            db_path: PathBuf::from(":memory:"),
        };
        store.init_schema()?;
        Ok(store)
    }

    pub fn db_path(&self) -> &Path {
        &self.db_path
    }

    fn init_schema(&self) -> StorageResult<()> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute_batch(
            r#"
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA foreign_keys = ON;
            PRAGMA busy_timeout = 5000;

            CREATE TABLE IF NOT EXISTS sessions (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                mode TEXT NOT NULL DEFAULT 'chat',
                workspace_path TEXT,
                system_prompt_id TEXT,
                provider_profile_id TEXT,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS messages (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id TEXT NOT NULL,
                seq INTEGER NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                reasoning_content TEXT,
                tool_calls_json TEXT,
                tool_call_id TEXT,
                token_estimate INTEGER NOT NULL DEFAULT 0,
                pinned INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL,
                UNIQUE(session_id, seq),
                FOREIGN KEY (session_id) REFERENCES sessions(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_messages_session_seq
                ON messages(session_id, seq);

            CREATE TABLE IF NOT EXISTS compactions (
                id TEXT PRIMARY KEY,
                session_id TEXT NOT NULL,
                start_seq INTEGER NOT NULL,
                end_seq INTEGER NOT NULL,
                summary_text TEXT NOT NULL,
                tokens_before INTEGER NOT NULL,
                tokens_after INTEGER NOT NULL,
                model_used TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                FOREIGN KEY (session_id) REFERENCES sessions(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_compactions_session_end
                ON compactions(session_id, end_seq DESC);

            CREATE TABLE IF NOT EXISTS artifacts (
                id TEXT PRIMARY KEY,
                session_id TEXT NOT NULL,
                message_seq INTEGER,
                kind TEXT NOT NULL,
                mime TEXT NOT NULL,
                byte_len INTEGER NOT NULL,
                content TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                FOREIGN KEY (session_id) REFERENCES sessions(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS provider_profiles (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                base_url TEXT NOT NULL,
                api_key TEXT NOT NULL DEFAULT '',
                model TEXT NOT NULL,
                compaction_model TEXT,
                embedding_model TEXT,
                context_window_tokens INTEGER NOT NULL DEFAULT 32768,
                max_output_tokens INTEGER NOT NULL DEFAULT 4096,
                temperature REAL NOT NULL DEFAULT 0.7,
                updated_at INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS message_embeddings (
                message_id INTEGER PRIMARY KEY,
                model TEXT NOT NULL,
                dim INTEGER NOT NULL,
                vector BLOB NOT NULL,
                created_at INTEGER NOT NULL,
                FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS app_settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS system_prompt_presets (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                content TEXT NOT NULL,
                updated_at INTEGER NOT NULL
            );

            CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(
                content,
                reasoning_content,
                tool_calls_json,
                content='messages',
                content_rowid='id',
                tokenize='porter unicode61'
            );

            CREATE TRIGGER IF NOT EXISTS messages_ai AFTER INSERT ON messages BEGIN
                INSERT INTO messages_fts(rowid, content, reasoning_content, tool_calls_json)
                VALUES (new.id, new.content, COALESCE(new.reasoning_content, ''), COALESCE(new.tool_calls_json, ''));
            END;

            CREATE TRIGGER IF NOT EXISTS messages_ad AFTER DELETE ON messages BEGIN
                INSERT INTO messages_fts(messages_fts, rowid, content, reasoning_content, tool_calls_json)
                VALUES ('delete', old.id, old.content, COALESCE(old.reasoning_content, ''), COALESCE(old.tool_calls_json, ''));
            END;

            CREATE TRIGGER IF NOT EXISTS messages_au AFTER UPDATE ON messages BEGIN
                INSERT INTO messages_fts(messages_fts, rowid, content, reasoning_content, tool_calls_json)
                VALUES ('delete', old.id, old.content, COALESCE(old.reasoning_content, ''), COALESCE(old.tool_calls_json, ''));
                INSERT INTO messages_fts(rowid, content, reasoning_content, tool_calls_json)
                VALUES (new.id, new.content, COALESCE(new.reasoning_content, ''), COALESCE(new.tool_calls_json, ''));
            END;
            "#,
        )?;
        // Non-destructive migration for Phase 1 databases missing `embedding_model`.
        let has_embed_col: bool = conn
            .prepare("PRAGMA table_info(provider_profiles)")?
            .query_map([], |row| row.get::<_, String>(1))?
            .flatten()
            .any(|name| name == "embedding_model");
        if !has_embed_col {
            conn.execute(
                "ALTER TABLE provider_profiles ADD COLUMN embedding_model TEXT",
                [],
            )?;
        }
        let has_pinned_col: bool = conn
            .prepare("PRAGMA table_info(messages)")?
            .query_map([], |row| row.get::<_, String>(1))?
            .flatten()
            .any(|name| name == "pinned");
        if !has_pinned_col {
            conn.execute(
                "ALTER TABLE messages ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0",
                [],
            )?;
        }
        Ok(())
    }

    pub fn create_session(
        &self,
        title: Option<&str>,
        mode: AgentMode,
        workspace_path: Option<&str>,
        provider_profile_id: Option<&str>,
    ) -> StorageResult<SessionRecord> {
        let now = Utc::now().timestamp_millis();
        let id = Uuid::new_v4().to_string();
        let title = title
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("New Chat")
            .to_string();
        let mode_str = mode_to_str(mode);

        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO sessions (id, title, mode, workspace_path, provider_profile_id, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![id, title, mode_str, workspace_path, provider_profile_id, now, now],
        )?;

        Ok(SessionRecord {
            id,
            title,
            mode,
            workspace_path: workspace_path.map(ToString::to_string),
            system_prompt_id: None,
            provider_profile_id: provider_profile_id.map(ToString::to_string),
            message_count: 0,
            created_at: now,
            updated_at: now,
        })
    }

    pub fn list_sessions(&self) -> StorageResult<Vec<SessionRecord>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT s.id, s.title, s.mode, s.workspace_path, s.system_prompt_id,
                    s.provider_profile_id, COUNT(m.id) AS msg_count,
                    s.created_at, s.updated_at
             FROM sessions s
             LEFT JOIN messages m ON m.session_id = s.id
             GROUP BY s.id
             ORDER BY s.updated_at DESC",
        )?;
        let rows = stmt.query_map([], map_session_row)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    pub fn get_session(&self, session_id: &str) -> StorageResult<SessionRecord> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.query_row(
            "SELECT s.id, s.title, s.mode, s.workspace_path, s.system_prompt_id,
                    s.provider_profile_id, COUNT(m.id) AS msg_count,
                    s.created_at, s.updated_at
             FROM sessions s
             LEFT JOIN messages m ON m.session_id = s.id
             WHERE s.id = ?1
             GROUP BY s.id",
            params![session_id],
            map_session_row,
        )
        .optional()?
        .ok_or_else(|| StorageError::NotFound(session_id.to_string()))
    }

    pub fn rename_session(&self, session_id: &str, title: &str) -> StorageResult<()> {
        let now = Utc::now().timestamp_millis();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "UPDATE sessions SET title = ?1, updated_at = ?2 WHERE id = ?3",
            params![title.trim(), now, session_id],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(session_id.to_string()));
        }
        Ok(())
    }

    pub fn set_session_mode(&self, session_id: &str, mode: AgentMode) -> StorageResult<()> {
        let now = Utc::now().timestamp_millis();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "UPDATE sessions SET mode = ?1, updated_at = ?2 WHERE id = ?3",
            params![mode_to_str(mode), now, session_id],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(session_id.to_string()));
        }
        Ok(())
    }

    pub fn set_session_workspace(
        &self,
        session_id: &str,
        workspace_path: Option<&str>,
    ) -> StorageResult<()> {
        let now = Utc::now().timestamp_millis();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "UPDATE sessions SET workspace_path = ?1, updated_at = ?2 WHERE id = ?3",
            params![workspace_path, now, session_id],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(session_id.to_string()));
        }
        Ok(())
    }

    pub fn set_session_system_prompt(
        &self,
        session_id: &str,
        preset_id: Option<&str>,
    ) -> StorageResult<()> {
        let now = Utc::now().timestamp_millis();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "UPDATE sessions SET system_prompt_id = ?1, updated_at = ?2 WHERE id = ?3",
            params![preset_id, now, session_id],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(session_id.to_string()));
        }
        Ok(())
    }

    pub fn list_system_prompt_presets(&self) -> StorageResult<Vec<SystemPromptPreset>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT id, name, content, updated_at
             FROM system_prompt_presets
             ORDER BY name COLLATE NOCASE ASC",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(SystemPromptPreset {
                id: r.get(0)?,
                name: r.get(1)?,
                content: r.get(2)?,
                updated_at: r.get(3)?,
            })
        })?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    pub fn get_system_prompt_preset(
        &self,
        preset_id: &str,
    ) -> StorageResult<Option<SystemPromptPreset>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        Ok(conn
            .query_row(
                "SELECT id, name, content, updated_at
                 FROM system_prompt_presets
                 WHERE id = ?1",
                params![preset_id],
                |r| {
                    Ok(SystemPromptPreset {
                        id: r.get(0)?,
                        name: r.get(1)?,
                        content: r.get(2)?,
                        updated_at: r.get(3)?,
                    })
                },
            )
            .optional()?)
    }

    pub fn save_system_prompt_preset(
        &self,
        id: Option<&str>,
        name: &str,
        content: &str,
    ) -> StorageResult<SystemPromptPreset> {
        let now = Utc::now().timestamp_millis();
        let pid = id
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string)
            .unwrap_or_else(|| Uuid::new_v4().to_string());
        let name = name.trim().to_string();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO system_prompt_presets (id, name, content, updated_at)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT(id) DO UPDATE SET
                 name = excluded.name,
                 content = excluded.content,
                 updated_at = excluded.updated_at",
            params![pid, name, content, now],
        )?;
        Ok(SystemPromptPreset {
            id: pid,
            name,
            content: content.to_string(),
            updated_at: now,
        })
    }

    pub fn delete_system_prompt_preset(&self, preset_id: &str) -> StorageResult<()> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "UPDATE sessions SET system_prompt_id = NULL WHERE system_prompt_id = ?1",
            params![preset_id],
        )?;
        conn.execute(
            "DELETE FROM system_prompt_presets WHERE id = ?1",
            params![preset_id],
        )?;
        Ok(())
    }

    pub fn insert_artifact(
        &self,
        session_id: &str,
        message_seq: Option<i64>,
        kind: &str,
        mime: &str,
        content: &str,
    ) -> StorageResult<String> {
        let id = Uuid::new_v4().to_string();
        let now = Utc::now().timestamp_millis();
        let byte_len = content.len() as i64;
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO artifacts (id, session_id, message_seq, kind, mime, byte_len, content, created_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            params![id, session_id, message_seq, kind, mime, byte_len, content, now],
        )?;
        Ok(id)
    }

    pub fn get_artifact(&self, artifact_id: &str) -> StorageResult<Option<String>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        Ok(conn
            .query_row(
                "SELECT content FROM artifacts WHERE id = ?1",
                params![artifact_id],
                |r| r.get(0),
            )
            .optional()?)
    }

    pub fn list_session_images(
        &self,
        session_id: &str,
    ) -> StorageResult<Vec<(i64, String, String, String)>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT COALESCE(message_seq, 0), id, mime, content
             FROM artifacts
             WHERE session_id = ?1 AND kind = 'image'
             ORDER BY created_at ASC",
        )?;
        let rows = stmt.query_map(params![session_id], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
        })?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    pub fn delete_session(&self, session_id: &str) -> StorageResult<()> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute("DELETE FROM sessions WHERE id = ?1", params![session_id])?;
        Ok(())
    }

    pub fn append_message(&self, session_id: &str, msg: &NewMessage) -> StorageResult<MessageRecord> {
        let now = Utc::now().timestamp_millis();
        let mut conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let tx = conn.transaction()?;

        let exists: bool = tx
            .query_row(
                "SELECT 1 FROM sessions WHERE id = ?1",
                params![session_id],
                |_| Ok(true),
            )
            .optional()?
            .unwrap_or(false);
        if !exists {
            return Err(StorageError::NotFound(session_id.to_string()));
        }

        let next_seq: i64 = tx.query_row(
            "SELECT COALESCE(MAX(seq), 0) + 1 FROM messages WHERE session_id = ?1",
            params![session_id],
            |row| row.get(0),
        )?;

        tx.execute(
            "INSERT INTO messages (
                session_id, seq, role, content, reasoning_content,
                tool_calls_json, tool_call_id, token_estimate, created_at
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
            params![
                session_id,
                next_seq,
                msg.role,
                msg.content,
                msg.reasoning_content,
                msg.tool_calls_json,
                msg.tool_call_id,
                msg.token_estimate,
                now
            ],
        )?;

        tx.execute(
            "UPDATE sessions SET updated_at = ?1 WHERE id = ?2",
            params![now, session_id],
        )?;
        tx.commit()?;

        Ok(MessageRecord {
            seq: next_seq,
            session_id: session_id.to_string(),
            role: msg.role.clone(),
            content: msg.content.clone(),
            reasoning_content: msg.reasoning_content.clone(),
            tool_calls_json: msg.tool_calls_json.clone(),
            tool_call_id: msg.tool_call_id.clone(),
            token_estimate: msg.token_estimate,
            pinned: false,
            created_at: now,
        })
    }

    pub fn set_message_pinned(
        &self,
        session_id: &str,
        seq: i64,
        pinned: bool,
    ) -> StorageResult<()> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "UPDATE messages SET pinned = ?1 WHERE session_id = ?2 AND seq = ?3",
            params![if pinned { 1 } else { 0 }, session_id, seq],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(format!("{session_id}#{seq}")));
        }
        Ok(())
    }

    /// Non-destructively forks `session_id` into a new session containing
    /// messages `1..=up_to_seq` (leaving the original session untouched).
    pub fn fork_session_at(
        &self,
        session_id: &str,
        up_to_seq: i64,
        new_title: Option<&str>,
    ) -> StorageResult<SessionRecord> {
        let original = self.get_session(session_id)?;
        let title = new_title
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string)
            .unwrap_or_else(|| format!("{} (fork #{})", original.title, up_to_seq));
        let forked = self.create_session(
            Some(&title),
            original.mode,
            original.workspace_path.as_deref(),
            original.provider_profile_id.as_deref(),
        )?;
        if let Some(ref pid) = original.system_prompt_id {
            let _ = self.set_session_system_prompt(&forked.id, Some(pid));
        }
        let msgs = self.read_transcript_range(session_id, 1, up_to_seq)?;
        for m in msgs {
            let saved = self.append_message(
                &forked.id,
                &NewMessage {
                    role: m.role,
                    content: m.content,
                    reasoning_content: m.reasoning_content,
                    tool_calls_json: m.tool_calls_json,
                    tool_call_id: m.tool_call_id,
                    token_estimate: m.token_estimate,
                },
            )?;
            if m.pinned {
                let _ = self.set_message_pinned(&forked.id, saved.seq, true);
            }
        }
        self.get_session(&forked.id)
    }

    /// Removes messages with `seq >= from_seq` and drops any compaction that
    /// covered those messages (used for in-place Retry / Edit & Regenerate).
    pub fn delete_messages_from(&self, session_id: &str, from_seq: i64) -> StorageResult<()> {
        let mut conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let tx = conn.transaction()?;
        tx.execute(
            "DELETE FROM messages WHERE session_id = ?1 AND seq >= ?2",
            params![session_id, from_seq],
        )?;
        tx.execute(
            "DELETE FROM compactions WHERE session_id = ?1 AND end_seq >= ?2",
            params![session_id, from_seq],
        )?;
        let now = Utc::now().timestamp_millis();
        tx.execute(
            "UPDATE sessions SET updated_at = ?1 WHERE id = ?2",
            params![now, session_id],
        )?;
        tx.commit()?;
        Ok(())
    }

    pub fn list_messages(
        &self,
        session_id: &str,
        limit: Option<i64>,
        before_seq: Option<i64>,
    ) -> StorageResult<Vec<MessageRecord>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut out = Vec::new();
        match (limit, before_seq) {
            (Some(lim), Some(before)) => {
                let mut stmt = conn.prepare(
                    "SELECT seq, session_id, role, content, reasoning_content,
                            tool_calls_json, tool_call_id, token_estimate, pinned, created_at
                     FROM messages
                     WHERE session_id = ?1 AND seq < ?2
                     ORDER BY seq DESC
                     LIMIT ?3",
                )?;
                let rows = stmt.query_map(params![session_id, before, lim], map_message_row)?;
                for row in rows {
                    out.push(row?);
                }
                out.reverse();
            }
            (Some(lim), None) => {
                let mut stmt = conn.prepare(
                    "SELECT seq, session_id, role, content, reasoning_content,
                            tool_calls_json, tool_call_id, token_estimate, pinned, created_at
                     FROM messages
                     WHERE session_id = ?1
                     ORDER BY seq DESC
                     LIMIT ?2",
                )?;
                let rows = stmt.query_map(params![session_id, lim], map_message_row)?;
                for row in rows {
                    out.push(row?);
                }
                out.reverse();
            }
            (None, _) => {
                let mut stmt = conn.prepare(
                    "SELECT seq, session_id, role, content, reasoning_content,
                            tool_calls_json, tool_call_id, token_estimate, pinned, created_at
                     FROM messages
                     WHERE session_id = ?1
                     ORDER BY seq ASC",
                )?;
                let rows = stmt.query_map(params![session_id], map_message_row)?;
                for row in rows {
                    out.push(row?);
                }
            }
        }
        Ok(out)
    }

    pub fn read_transcript_range(
        &self,
        session_id: &str,
        start_seq: i64,
        end_seq: i64,
    ) -> StorageResult<Vec<MessageRecord>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT seq, session_id, role, content, reasoning_content,
                    tool_calls_json, tool_call_id, token_estimate, pinned, created_at
             FROM messages
             WHERE session_id = ?1 AND seq BETWEEN ?2 AND ?3
             ORDER BY seq ASC",
        )?;
        let rows = stmt.query_map(params![session_id, start_seq, end_seq], map_message_row)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    /// Searches the full on-disk transcript (even turns already compacted out of
    /// the model context window) using SQLite FTS5 BM25 ranking.
    pub fn search_transcript(
        &self,
        query: &str,
        session_id: Option<&str>,
        limit: usize,
    ) -> StorageResult<Vec<TranscriptSearchHit>> {
        let trimmed = query.trim();
        if trimmed.is_empty() {
            return Ok(Vec::new());
        }
        let fts_query = sanitize_fts_query(trimmed);
        if fts_query.is_empty() {
            return Ok(Vec::new());
        }

        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let limit_i64 = limit.clamp(1, 200) as i64;
        let mut hits = Vec::new();

        if let Some(sid) = session_id {
            let mut stmt = conn.prepare(
                "SELECT m.session_id, s.title, m.seq, m.role,
                        snippet(messages_fts, 0, '[', ']', '…', 20) AS snip,
                        bm25(messages_fts) AS rank,
                        m.created_at
                 FROM messages_fts
                 JOIN messages m ON m.id = messages_fts.rowid
                 JOIN sessions s ON s.id = m.session_id
                 WHERE messages_fts MATCH ?1 AND m.session_id = ?2
                 ORDER BY rank ASC
                 LIMIT ?3",
            )?;
            let rows = stmt.query_map(params![fts_query, sid, limit_i64], map_hit_row)?;
            for row in rows {
                hits.push(row?);
            }
        } else {
            let mut stmt = conn.prepare(
                "SELECT m.session_id, s.title, m.seq, m.role,
                        snippet(messages_fts, 0, '[', ']', '…', 20) AS snip,
                        bm25(messages_fts) AS rank,
                        m.created_at
                 FROM messages_fts
                 JOIN messages m ON m.id = messages_fts.rowid
                 JOIN sessions s ON s.id = m.session_id
                 WHERE messages_fts MATCH ?1
                 ORDER BY rank ASC
                 LIMIT ?2",
            )?;
            let rows = stmt.query_map(params![fts_query, limit_i64], map_hit_row)?;
            for row in rows {
                hits.push(row?);
            }
        }

        Ok(hits)
    }

    pub fn list_compactions(&self, session_id: &str) -> StorageResult<Vec<CompactionRecord>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT id, session_id, start_seq, end_seq, summary_text,
                    tokens_before, tokens_after, model_used, created_at
             FROM compactions
             WHERE session_id = ?1
             ORDER BY end_seq ASC",
        )?;
        let rows = stmt.query_map(params![session_id], map_compaction_row)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    pub fn latest_compaction(&self, session_id: &str) -> StorageResult<Option<CompactionRecord>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        Ok(conn
            .query_row(
                "SELECT id, session_id, start_seq, end_seq, summary_text,
                        tokens_before, tokens_after, model_used, created_at
                 FROM compactions
                 WHERE session_id = ?1
                 ORDER BY end_seq DESC
                 LIMIT 1",
                params![session_id],
                map_compaction_row,
            )
            .optional()?)
    }

    pub fn insert_compaction(
        &self,
        session_id: &str,
        start_seq: i64,
        end_seq: i64,
        summary_text: &str,
        tokens_before: i64,
        tokens_after: i64,
        model_used: &str,
    ) -> StorageResult<CompactionRecord> {
        let now = Utc::now().timestamp_millis();
        let id = Uuid::new_v4().to_string();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO compactions (
                id, session_id, start_seq, end_seq, summary_text,
                tokens_before, tokens_after, model_used, created_at
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
            params![
                id,
                session_id,
                start_seq,
                end_seq,
                summary_text,
                tokens_before,
                tokens_after,
                model_used,
                now
            ],
        )?;
        Ok(CompactionRecord {
            id,
            session_id: session_id.to_string(),
            start_seq,
            end_seq,
            summary_text: summary_text.to_string(),
            tokens_before,
            tokens_after,
            model_used: model_used.to_string(),
            created_at: now,
        })
    }

    pub fn update_compaction_summary(
        &self,
        compaction_id: &str,
        summary_text: &str,
        tokens_after: i64,
    ) -> StorageResult<()> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "UPDATE compactions SET summary_text = ?1, tokens_after = ?2 WHERE id = ?3",
            params![summary_text, tokens_after, compaction_id],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(compaction_id.to_string()));
        }
        Ok(())
    }

    pub fn save_provider_profile(&self, profile: &ProviderProfile) -> StorageResult<()> {
        let now = Utc::now().timestamp_millis();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO provider_profiles (
                id, name, base_url, api_key, model, compaction_model, embedding_model,
                context_window_tokens, max_output_tokens, temperature, updated_at
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
            ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                base_url = excluded.base_url,
                api_key = excluded.api_key,
                model = excluded.model,
                compaction_model = excluded.compaction_model,
                embedding_model = excluded.embedding_model,
                context_window_tokens = excluded.context_window_tokens,
                max_output_tokens = excluded.max_output_tokens,
                temperature = excluded.temperature,
                updated_at = excluded.updated_at",
            params![
                profile.id,
                profile.name,
                profile.base_url,
                profile.api_key,
                profile.model,
                profile.compaction_model,
                profile.embedding_model,
                profile.context_window_tokens,
                profile.max_output_tokens,
                profile.temperature,
                now
            ],
        )?;
        Ok(())
    }

    pub fn list_provider_profiles(&self) -> StorageResult<Vec<ProviderProfile>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut stmt = conn.prepare(
            "SELECT id, name, base_url, api_key, model, compaction_model, embedding_model,
                    context_window_tokens, max_output_tokens, temperature
             FROM provider_profiles
             ORDER BY updated_at DESC",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(ProviderProfile {
                id: row.get(0)?,
                name: row.get(1)?,
                base_url: row.get(2)?,
                api_key: row.get(3)?,
                model: row.get(4)?,
                compaction_model: row.get(5)?,
                embedding_model: row.get(6)?,
                context_window_tokens: row.get(7)?,
                max_output_tokens: row.get(8)?,
                temperature: row.get(9)?,
            })
        })?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row?);
        }
        Ok(out)
    }

    pub fn get_provider_profile(&self, profile_id: &str) -> StorageResult<Option<ProviderProfile>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        Ok(conn
            .query_row(
                "SELECT id, name, base_url, api_key, model, compaction_model, embedding_model,
                        context_window_tokens, max_output_tokens, temperature
                 FROM provider_profiles
                 WHERE id = ?1",
                params![profile_id],
                |row| {
                    Ok(ProviderProfile {
                        id: row.get(0)?,
                        name: row.get(1)?,
                        base_url: row.get(2)?,
                        api_key: row.get(3)?,
                        model: row.get(4)?,
                        compaction_model: row.get(5)?,
                        embedding_model: row.get(6)?,
                        context_window_tokens: row.get(7)?,
                        max_output_tokens: row.get(8)?,
                        temperature: row.get(9)?,
                    })
                },
            )
            .optional()?)
    }

    pub fn delete_provider_profile(&self, profile_id: &str) -> StorageResult<()> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "DELETE FROM provider_profiles WHERE id = ?1",
            params![profile_id],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(profile_id.to_string()));
        }
        Ok(())
    }

    pub fn set_session_provider_profile(
        &self,
        session_id: &str,
        profile_id: Option<&str>,
    ) -> StorageResult<()> {
        let now = Utc::now().timestamp_millis();
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let changed = conn.execute(
            "UPDATE sessions SET provider_profile_id = ?1, updated_at = ?2 WHERE id = ?3",
            params![profile_id, now, session_id],
        )?;
        if changed == 0 {
            return Err(StorageError::NotFound(session_id.to_string()));
        }
        Ok(())
    }

    pub fn message_rowid(&self, session_id: &str, seq: i64) -> StorageResult<Option<i64>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        Ok(conn
            .query_row(
                "SELECT id FROM messages WHERE session_id = ?1 AND seq = ?2",
                params![session_id, seq],
                |r| r.get(0),
            )
            .optional()?)
    }

    pub fn upsert_message_embedding(
        &self,
        message_id: i64,
        model: &str,
        vector: &[f32],
    ) -> StorageResult<()> {
        let now = Utc::now().timestamp_millis();
        let bytes = encode_f32_le(vector);
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO message_embeddings (message_id, model, dim, vector, created_at)
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(message_id) DO UPDATE SET
                 model = excluded.model,
                 dim = excluded.dim,
                 vector = excluded.vector,
                 created_at = excluded.created_at",
            params![message_id, model, vector.len() as i64, bytes, now],
        )?;
        Ok(())
    }

    pub fn unembedded_messages(
        &self,
        session_id: Option<&str>,
        model: &str,
        limit: usize,
    ) -> StorageResult<Vec<(i64, String)>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let lim = limit.clamp(1, 500) as i64;
        let mut out = Vec::new();
        if let Some(sid) = session_id {
            let mut stmt = conn.prepare(
                "SELECT m.id, m.content
                 FROM messages m
                 LEFT JOIN message_embeddings e
                   ON e.message_id = m.id AND e.model = ?2
                 WHERE m.session_id = ?1 AND e.message_id IS NULL
                   AND m.role IN ('user', 'assistant') AND length(trim(m.content)) > 0
                 ORDER BY m.id ASC
                 LIMIT ?3",
            )?;
            let rows = stmt.query_map(params![sid, model, lim], |r| Ok((r.get(0)?, r.get(1)?)))?;
            for row in rows {
                out.push(row?);
            }
        } else {
            let mut stmt = conn.prepare(
                "SELECT m.id, m.content
                 FROM messages m
                 LEFT JOIN message_embeddings e
                   ON e.message_id = m.id AND e.model = ?1
                 WHERE e.message_id IS NULL
                   AND m.role IN ('user', 'assistant') AND length(trim(m.content)) > 0
                 ORDER BY m.id ASC
                 LIMIT ?2",
            )?;
            let rows = stmt.query_map(params![model, lim], |r| Ok((r.get(0)?, r.get(1)?)))?;
            for row in rows {
                out.push(row?);
            }
        }
        Ok(out)
    }

    pub fn embedding_count(&self, model: Option<&str>) -> StorageResult<i64> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let count: i64 = if let Some(m) = model {
            conn.query_row(
                "SELECT COUNT(*) FROM message_embeddings WHERE model = ?1",
                params![m],
                |r| r.get(0),
            )?
        } else {
            conn.query_row("SELECT COUNT(*) FROM message_embeddings", [], |r| r.get(0))?
        };
        Ok(count)
    }

    pub fn semantic_search(
        &self,
        query_vec: &[f32],
        session_id: Option<&str>,
        limit: usize,
    ) -> StorageResult<Vec<TranscriptSearchHit>> {
        if query_vec.is_empty() {
            return Ok(Vec::new());
        }
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        let mut candidates = Vec::new();
        let collect = |row: &rusqlite::Row<'_>| {
            let blob: Vec<u8> = row.get(5)?;
            let content: String = row.get(4)?;
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, String>(3)?,
                content,
                blob,
                row.get::<_, i64>(6)?,
            ))
        };

        if let Some(sid) = session_id {
            let mut stmt = conn.prepare(
                "SELECT m.session_id, s.title, m.seq, m.role, m.content, e.vector, m.created_at
                 FROM message_embeddings e
                 JOIN messages m ON m.id = e.message_id
                 JOIN sessions s ON s.id = m.session_id
                 WHERE m.session_id = ?1 AND e.dim = ?2",
            )?;
            let rows = stmt.query_map(params![sid, query_vec.len() as i64], collect)?;
            for row in rows {
                candidates.push(row?);
            }
        } else {
            let mut stmt = conn.prepare(
                "SELECT m.session_id, s.title, m.seq, m.role, m.content, e.vector, m.created_at
                 FROM message_embeddings e
                 JOIN messages m ON m.id = e.message_id
                 JOIN sessions s ON s.id = m.session_id
                 WHERE e.dim = ?1",
            )?;
            let rows = stmt.query_map(params![query_vec.len() as i64], collect)?;
            for row in rows {
                candidates.push(row?);
            }
        }

        let mut scored: Vec<TranscriptSearchHit> = candidates
            .into_iter()
            .filter_map(|(sid, title, seq, role, content, blob, created_at)| {
                let vec = decode_f32_le(&blob);
                let sim = cosine_similarity(query_vec, &vec);
                if sim <= 0.15 {
                    return None;
                }
                let snippet: String = content
                    .split_whitespace()
                    .collect::<Vec<_>>()
                    .join(" ")
                    .chars()
                    .take(140)
                    .collect();
                Some(TranscriptSearchHit {
                    session_id: sid,
                    session_title: title,
                    seq,
                    role,
                    snippet,
                    rank: sim as f64,
                    match_source: "semantic".to_string(),
                    created_at,
                })
            })
            .collect();

        scored.sort_by(|a, b| b.rank.partial_cmp(&a.rank).unwrap_or(std::cmp::Ordering::Equal));
        scored.truncate(limit.clamp(1, 200));
        Ok(scored)
    }

    /// Combines FTS5 keyword hits and semantic cosine hits via Reciprocal Rank
    /// Fusion (RRF: `1 / (60 + rank)`).
    pub fn hybrid_search(
        &self,
        query: &str,
        query_vec: Option<&[f32]>,
        session_id: Option<&str>,
        limit: usize,
    ) -> StorageResult<Vec<TranscriptSearchHit>> {
        let keyword_hits = self.search_transcript(query, session_id, limit * 2)?;
        let Some(vec) = query_vec else {
            return Ok(keyword_hits.into_iter().take(limit).collect());
        };
        let semantic_hits = self.semantic_search(vec, session_id, limit * 2)?;
        if semantic_hits.is_empty() {
            return Ok(keyword_hits.into_iter().take(limit).collect());
        }
        Ok(rrf_fuse(keyword_hits, semantic_hits, limit))
    }

    pub fn get_setting(&self, key: &str) -> StorageResult<Option<String>> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        Ok(conn
            .query_row(
                "SELECT value FROM app_settings WHERE key = ?1",
                params![key],
                |r| r.get(0),
            )
            .optional()?)
    }

    pub fn set_setting(&self, key: &str, value: &str) -> StorageResult<()> {
        let conn = self.conn.lock().map_err(|_| StorageError::LockPoisoned)?;
        conn.execute(
            "INSERT INTO app_settings (key, value) VALUES (?1, ?2)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            params![key, value],
        )?;
        Ok(())
    }

    pub fn export_session_json(&self, session_id: &str) -> StorageResult<String> {
        let snapshot = SessionSnapshot {
            version: 1,
            session: self.get_session(session_id)?,
            messages: self.list_messages(session_id, None, None)?,
            compactions: self.list_compactions(session_id)?,
        };
        Ok(serde_json::to_string_pretty(&snapshot)?)
    }

    pub fn export_session_markdown(&self, session_id: &str) -> StorageResult<String> {
        let session = self.get_session(session_id)?;
        let messages = self.list_messages(session_id, None, None)?;
        let mut md = format!("# {}\n\n- Mode: `{}`\n\n---\n\n", session.title, mode_to_str(session.mode));
        for msg in messages {
            let role_label = match msg.role.as_str() {
                "user" => "User",
                "assistant" => "Artoo",
                "tool" => "Tool",
                other => other,
            };
            md.push_str(&format!("## #{}: {}\n\n", msg.seq, role_label));
            if let Some(ref r) = msg.reasoning_content {
                if !r.trim().is_empty() {
                    md.push_str(&format!("<details><summary>Reasoning</summary>\n\n{}\n\n</details>\n\n", r));
                }
            }
            md.push_str(&msg.content);
            md.push_str("\n\n");
        }
        Ok(md)
    }

    pub fn import_session_json(&self, json: &str) -> StorageResult<SessionRecord> {
        let snapshot: SessionSnapshot = serde_json::from_str(json)?;
        let new_session = self.create_session(
            Some(&snapshot.session.title),
            snapshot.session.mode,
            snapshot.session.workspace_path.as_deref(),
            snapshot.session.provider_profile_id.as_deref(),
        )?;
        for msg in snapshot.messages {
            self.append_message(
                &new_session.id,
                &NewMessage {
                    role: msg.role,
                    content: msg.content,
                    reasoning_content: msg.reasoning_content,
                    tool_calls_json: msg.tool_calls_json,
                    tool_call_id: msg.tool_call_id,
                    token_estimate: msg.token_estimate,
                },
            )?;
        }
        self.get_session(&new_session.id)
    }
}

fn mode_to_str(mode: AgentMode) -> &'static str {
    match mode {
        AgentMode::Chat => "chat",
        AgentMode::Plan => "plan",
        AgentMode::Build => "build",
    }
}

fn str_to_mode(s: &str) -> AgentMode {
    match s {
        "plan" => AgentMode::Plan,
        "build" => AgentMode::Build,
        _ => AgentMode::Chat,
    }
}

fn map_session_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<SessionRecord> {
    let mode_str: String = row.get(2)?;
    Ok(SessionRecord {
        id: row.get(0)?,
        title: row.get(1)?,
        mode: str_to_mode(&mode_str),
        workspace_path: row.get(3)?,
        system_prompt_id: row.get(4)?,
        provider_profile_id: row.get(5)?,
        message_count: row.get(6)?,
        created_at: row.get(7)?,
        updated_at: row.get(8)?,
    })
}

fn map_message_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<MessageRecord> {
    let pinned_int: i64 = row.get(8)?;
    Ok(MessageRecord {
        seq: row.get(0)?,
        session_id: row.get(1)?,
        role: row.get(2)?,
        content: row.get(3)?,
        reasoning_content: row.get(4)?,
        tool_calls_json: row.get(5)?,
        tool_call_id: row.get(6)?,
        token_estimate: row.get(7)?,
        pinned: pinned_int != 0,
        created_at: row.get(9)?,
    })
}

fn map_compaction_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<CompactionRecord> {
    Ok(CompactionRecord {
        id: row.get(0)?,
        session_id: row.get(1)?,
        start_seq: row.get(2)?,
        end_seq: row.get(3)?,
        summary_text: row.get(4)?,
        tokens_before: row.get(5)?,
        tokens_after: row.get(6)?,
        model_used: row.get(7)?,
        created_at: row.get(8)?,
    })
}

fn map_hit_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<TranscriptSearchHit> {
    Ok(TranscriptSearchHit {
        session_id: row.get(0)?,
        session_title: row.get(1)?,
        seq: row.get(2)?,
        role: row.get(3)?,
        snippet: row.get(4)?,
        rank: row.get(5)?,
        match_source: "keyword".to_string(),
        created_at: row.get(6)?,
    })
}

pub fn encode_f32_le(vec: &[f32]) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(vec.len() * 4);
    for v in vec {
        bytes.extend_from_slice(&v.to_le_bytes());
    }
    bytes
}

pub fn decode_f32_le(bytes: &[u8]) -> Vec<f32> {
    bytes
        .chunks_exact(4)
        .map(|chunk| f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]))
        .collect()
}

pub fn cosine_similarity(a: &[f32], b: &[f32]) -> f32 {
    if a.len() != b.len() || a.is_empty() {
        return 0.0;
    }
    let mut dot = 0.0f32;
    let mut na = 0.0f32;
    let mut nb = 0.0f32;
    for (x, y) in a.iter().zip(b.iter()) {
        dot += x * y;
        na += x * x;
        nb += y * y;
    }
    let denom = na.sqrt() * nb.sqrt();
    if denom == 0.0 {
        0.0
    } else {
        dot / denom
    }
}

/// Fuses keyword (FTS5) and semantic (embedding cosine) hit lists with RRF.
pub fn rrf_fuse(
    keyword_hits: Vec<TranscriptSearchHit>,
    semantic_hits: Vec<TranscriptSearchHit>,
    limit: usize,
) -> Vec<TranscriptSearchHit> {
    use std::collections::HashMap;
    const K: f64 = 60.0;
    let mut by_key: HashMap<(String, i64), (TranscriptSearchHit, f64, bool, bool)> = HashMap::new();

    for (idx, hit) in keyword_hits.into_iter().enumerate() {
        let key = (hit.session_id.clone(), hit.seq);
        let contrib = 1.0 / (K + (idx as f64) + 1.0);
        by_key
            .entry(key)
            .and_modify(|e| {
                e.1 += contrib;
                e.2 = true;
            })
            .or_insert((hit, contrib, true, false));
    }

    for (idx, hit) in semantic_hits.into_iter().enumerate() {
        let key = (hit.session_id.clone(), hit.seq);
        let contrib = 1.0 / (K + (idx as f64) + 1.0);
        by_key
            .entry(key)
            .and_modify(|e| {
                e.1 += contrib;
                e.3 = true;
            })
            .or_insert((hit, contrib, false, true));
    }

    let mut fused: Vec<TranscriptSearchHit> = by_key
        .into_values()
        .map(|(mut hit, score, kw, sem)| {
            hit.rank = score;
            hit.match_source = match (kw, sem) {
                (true, true) => "hybrid".to_string(),
                (true, false) => "keyword".to_string(),
                _ => "semantic".to_string(),
            };
            hit
        })
        .collect();

    fused.sort_by(|a, b| b.rank.partial_cmp(&a.rank).unwrap_or(std::cmp::Ordering::Equal));
    fused.truncate(limit.clamp(1, 200));
    fused
}

/// Converts free-form user search text into safe quoted FTS5 tokens so special
/// characters like `-`, `:`, `"`, or `(` don't raise SQLite syntax errors.
fn sanitize_fts_query(raw: &str) -> String {
    raw.split(|c: char| !c.is_alphanumeric() && c != '_')
        .filter(|tok| !tok.is_empty())
        .map(|tok| format!("\"{}\"*", tok))
        .collect::<Vec<_>>()
        .join(" ")
}

/// Quick character-based fallback token estimator (replaced/calibrated by
/// `tiktoken-rs` + API usage ratios in M3).
pub fn rough_token_estimate(text: &str) -> i64 {
    ((text.chars().count() as f64) / 4.0).ceil() as i64
}

/// Stores an API key in the OS keyring (`Secret Service` on Linux via pure-Rust D-Bus).
/// Returns `true` if saved to keyring, `false` if unavailable (caller may fall back).
#[cfg(target_os = "linux")]
pub fn keyring_set_api_key(profile_id: &str, api_key: &str) -> bool {
    let account = format!("provider:{profile_id}");
    let Ok(entry) = keyring::Entry::new("artoo", &account) else {
        return false;
    };
    if api_key.trim().is_empty() {
        let _ = entry.delete_credential();
        return true;
    }
    entry.set_password(api_key.trim()).is_ok()
}

#[cfg(not(target_os = "linux"))]
pub fn keyring_set_api_key(_profile_id: &str, _api_key: &str) -> bool {
    false
}

/// Reads an API key from the OS keyring if available.
#[cfg(target_os = "linux")]
pub fn keyring_get_api_key(profile_id: &str) -> Option<String> {
    let account = format!("provider:{profile_id}");
    let entry = keyring::Entry::new("artoo", &account).ok()?;
    match entry.get_password() {
        Ok(secret) if !secret.trim().is_empty() => Some(secret),
        _ => None,
    }
}

#[cfg(not(target_os = "linux"))]
pub fn keyring_get_api_key(_profile_id: &str) -> Option<String> {
    None
}

/// Removes an API key from the OS keyring if present.
#[cfg(target_os = "linux")]
pub fn keyring_delete_api_key(profile_id: &str) {
    let account = format!("provider:{profile_id}");
    if let Ok(entry) = keyring::Entry::new("artoo", &account) {
        let _ = entry.delete_credential();
    }
}

#[cfg(not(target_os = "linux"))]
pub fn keyring_delete_api_key(_profile_id: &str) {}
