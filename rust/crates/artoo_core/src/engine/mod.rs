//! Core turn orchestrator for Artoo.
//!
//! Coordinates SQLite persistence, layered system prompts, per-slot context
//! window budgeting (`tiktoken-rs` + API calibration), AnythingLLM-style
//! automatic & mid-turn compaction, OpenAI-compatible SSE streaming,
//! multi-step tool calling with OpenCode-style permissions, and cancellation.

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use thiserror::Error;
use tokio::sync::oneshot;
use tokio_util::sync::CancellationToken;

use crate::compaction::{generate_compaction, select_compaction_split};
use crate::context::{
    assemble_context, count_tokens_calibrated, count_tokens_raw, discover_workspace_rules,
    update_calibration, ContextBudgetConfig, ContextBudgetReport, DEFAULT_BASE_SYSTEM_PROMPT,
};
use crate::llm::{ChatMessage, LlmError, OpenAiClient, StreamChunk};
use crate::mcp::{McpManager, McpServerConfig, McpServerStatus, McpToolInfo};
use crate::storage::{
    keyring_delete_api_key, keyring_get_api_key, keyring_set_api_key, CompactionRecord,
    MessageRecord, NewMessage, ProviderProfile, StorageError, SystemPromptPreset, TranscriptStore,
};
use crate::tools::{
    build_approval_diff, evaluate_permission_with_rules, execute_tool_with_roots, mood_for_tool,
    parse_json_tool_calls, resolve_safe_path, schemas_for_mode, ApprovalChoice,
    PermissionDecision, PermissionRule, MAX_TOOL_OUTPUT_BYTES,
};
use crate::{AgentEvent, AgentMode, RobotHeadState};

const SETTING_BUDGET_CONFIG: &str = "context_budget_config";
const SETTING_SYSTEM_PROMPT: &str = "base_system_prompt";
const SETTING_PINNED_MEMORY: &str = "pinned_memory";
const SETTING_CALIBRATION: &str = "token_calibration_factor";
const SETTING_PERMISSION_RULES: &str = "permission_rules";
const SETTING_JSON_TOOL_FALLBACK: &str = "json_tool_fallback";
const SETTING_LOAD_WORKSPACE_RULES: &str = "load_workspace_rules";
const SETTING_MCP_SERVERS: &str = "mcp_servers";
const SETTING_AGENTS: &str = "agent_profiles";
const SETTING_SESSION_AGENTS: &str = "session_agent_map";
const SETTING_TOOL_SETTINGS: &str = "tool_settings";
const MAX_TOOL_STEPS: usize = 20;
const MAX_SUB_AGENT_STEPS: usize = 6;
const MAX_AGENT_MEMORY_BYTES: usize = 8 * 1024;
const MAX_OVERFLOW_RETRIES: u8 = 2;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ToolSettings {
    pub native_tool_calling: bool,
    pub auto_approve_reads: bool,
    pub auto_approve_safe_shell: bool,
    pub accessible_paths: Vec<String>,
}

impl Default for ToolSettings {
    fn default() -> Self {
        Self {
            native_tool_calling: true,
            auto_approve_reads: true,
            auto_approve_safe_shell: false,
            accessible_paths: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArtooPathsInfo {
    pub data_dir: String,
    pub skills_dir: String,
    pub db_path: String,
    pub skill_files: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AgentProfile {
    pub id: String,
    pub name: String,
    pub description: String,
    pub system_prompt: String,
    /// Private persistent skills & lessons learned across chats (updated via `/learn` or manual edit).
    pub skill_memory: String,
    /// `"chat"`, `"plan"`, or `"build"`.
    pub default_mode: String,
    /// Empty = allow all enabled MCP servers; non-empty = restrict to these server IDs.
    pub allowed_mcp_ids: Vec<String>,
    /// `"rectangle"`, `"square"`, `"circle"`, or `"hexagon"`.
    pub face_shape: String,
    pub updated_at: i64,
}

#[derive(Debug, Clone)]
pub struct WorkspaceRulesInfo {
    pub file_name: String,
    pub token_count: u32,
    pub preview: String,
}

#[derive(Debug, Clone)]
pub struct ImageAttachment {
    pub name: String,
    pub mime: String,
    pub data_base64: String,
}

#[derive(Debug, Clone)]
pub struct MessageImageRef {
    pub seq: i64,
    pub artifact_id: String,
    pub mime: String,
    pub data_base64: String,
}

#[derive(Debug, Clone)]
pub struct FileUndoSnapshot {
    pub path: PathBuf,
    pub previous_content: Option<String>,
}

#[derive(Debug, Error)]
pub enum EngineError {
    #[error("Storage error: {0}")]
    Storage(#[from] StorageError),
    #[error("LLM error: {0}")]
    Llm(#[from] LlmError),
    #[error("No provider profile configured. Open Settings to configure an OpenAI-compatible endpoint.")]
    MissingProvider,
    #[error("A generation is already running")]
    Busy,
    #[error("Not enough messages to compact yet")]
    NothingToCompact,
}

pub type EngineResult<T> = Result<T, EngineError>;

type PendingApprovalMap = HashMap<String, oneshot::Sender<(ApprovalChoice, Option<String>)>>;

#[derive(Clone)]
pub struct ArtooEngine {
    pub store: TranscriptStore,
    pub llm: OpenAiClient,
    pub mcp: McpManager,
    active_cancel: Arc<Mutex<Option<CancellationToken>>>,
    pending_approvals: Arc<Mutex<PendingApprovalMap>>,
    session_allows: Arc<Mutex<HashMap<String, HashSet<String>>>>,
    undo_stacks: Arc<Mutex<HashMap<String, Vec<FileUndoSnapshot>>>>,
}

impl ArtooEngine {
    pub fn open_default() -> EngineResult<Self> {
        let store = TranscriptStore::open_default()?;
        let engine = Self::new(store);
        engine.ensure_default_profile()?;
        engine.ensure_default_presets()?;
        engine.ensure_default_mcp_servers()?;
        engine.ensure_default_agents()?;
        engine.ensure_skills_dir();
        Ok(engine)
    }

    pub fn new(store: TranscriptStore) -> Self {
        Self {
            store,
            llm: OpenAiClient::new(),
            mcp: McpManager::new(),
            active_cancel: Arc::new(Mutex::new(None)),
            pending_approvals: Arc::new(Mutex::new(HashMap::new())),
            session_allows: Arc::new(Mutex::new(HashMap::new())),
            undo_stacks: Arc::new(Mutex::new(HashMap::new())),
        }
    }

    fn ensure_default_profile(&self) -> EngineResult<()> {
        if self.store.list_provider_profiles()?.is_empty() {
            self.store.save_provider_profile(&ProviderProfile {
                id: "default".to_string(),
                name: "OpenRouter (Free)".to_string(),
                base_url: "https://openrouter.ai/api/v1".to_string(),
                api_key: String::new(),
                model: "openrouter/free".to_string(),
                compaction_model: None,
                embedding_model: None,
                context_window_tokens: 128000,
                max_output_tokens: 4096,
                temperature: 0.7,
            })?;
        }
        Ok(())
    }

    fn ensure_default_presets(&self) -> EngineResult<()> {
        if self.store.list_system_prompt_presets()?.is_empty() {
            self.store.save_system_prompt_preset(
                Some("default"),
                "Default Assistant",
                DEFAULT_BASE_SYSTEM_PROMPT,
            )?;
            self.store.save_system_prompt_preset(
                Some("coder"),
                "Systems Architect",
                "You are Artoo, a pragmatic systems engineer. Favor simple, idiomatic, testable code, call out edge cases concisely, and verify changes before claiming success.",
            )?;
            self.store.save_system_prompt_preset(
                Some("reviewer"),
                "Code Reviewer",
                "You are Artoo acting as a rigorous code reviewer. Prioritize bugs, security flaws, race conditions, and maintainability issues over style nitpicks. Be concrete and cite exact lines.",
            )?;
            self.store.save_system_prompt_preset(
                Some("tutor"),
                "Concise Tutor",
                "You are Artoo acting as a clear, patient tutor. Explain concepts from first principles with short, concrete examples and minimal fluff.",
            )?;
        }
        Ok(())
    }

    fn ensure_default_mcp_servers(&self) -> EngineResult<()> {
        let defaults = vec![
            McpServerConfig {
                id: "builtin_web_search".to_string(),
                name: "Web Search (DuckDuckGo)".to_string(),
                transport: "stdio".to_string(),
                command: "npx".to_string(),
                args: vec!["-y".to_string(), "@oevortex/ddg_search".to_string()],
                url: String::new(),
                enabled: false,
            },
            McpServerConfig {
                id: "builtin_playwright".to_string(),
                name: "Playwright Browser".to_string(),
                transport: "stdio".to_string(),
                command: "npx".to_string(),
                args: vec!["-y".to_string(), "@playwright/mcp@latest".to_string()],
                url: String::new(),
                enabled: false,
            },
        ];

        let mut existing = self.list_mcp_servers();
        let mut changed = false;
        for def in defaults {
            if !existing.iter().any(|s| s.id == def.id) {
                existing.push(def);
                changed = true;
            }
        }
        if changed {
            let raw = serde_json::to_string(&existing).unwrap_or_default();
            self.store.set_setting(SETTING_MCP_SERVERS, &raw)?;
        }
        Ok(())
    }

    fn ensure_skills_dir(&self) {
        let dir = TranscriptStore::skills_dir();
        if std::fs::create_dir_all(&dir).is_ok() {
            let readme = dir.join("README.md");
            if !readme.exists() {
                let _ = std::fs::write(
                    &readme,
                    "# Artoo Skills Folder\n\nPlace reusable `.md` skill or workflow guides here.\nArtoo automatically sees this folder path and can read files inside it.\n",
                );
            }
        }
    }

    pub fn tool_settings(&self) -> ToolSettings {
        match self.store.get_setting(SETTING_TOOL_SETTINGS) {
            Ok(Some(raw)) => serde_json::from_str(&raw).unwrap_or_default(),
            _ => ToolSettings::default(),
        }
    }

    pub fn save_tool_settings(&self, settings: ToolSettings) -> EngineResult<()> {
        let raw = serde_json::to_string(&settings).unwrap_or_default();
        self.store.set_setting(SETTING_TOOL_SETTINGS, &raw)?;
        Ok(())
    }

    pub fn artoo_paths_info(&self) -> ArtooPathsInfo {
        let data_dir = TranscriptStore::portable_data_dir();
        let skills_dir = TranscriptStore::skills_dir();
        let _ = std::fs::create_dir_all(&skills_dir);
        let mut skill_files = Vec::new();
        if let Ok(rd) = std::fs::read_dir(&skills_dir) {
            for entry in rd.flatten() {
                let name = entry.file_name().to_string_lossy().to_string();
                if entry.path().is_file() && name.to_lowercase().ends_with(".md") {
                    skill_files.push(name);
                }
            }
        }
        skill_files.sort();
        ArtooPathsInfo {
            data_dir: data_dir.display().to_string(),
            skills_dir: skills_dir.display().to_string(),
            db_path: self.store.db_path().display().to_string(),
            skill_files,
        }
    }

    fn effective_accessible_roots(&self) -> Vec<PathBuf> {
        let mut roots = vec![
            TranscriptStore::skills_dir(),
            TranscriptStore::portable_data_dir(),
        ];
        for p in self.tool_settings().accessible_paths {
            let trimmed = p.trim();
            if !trimmed.is_empty() {
                roots.push(PathBuf::from(trimmed));
            }
        }
        roots
    }

    fn ensure_default_agents(&self) -> EngineResult<()> {
        if self.store.get_setting(SETTING_AGENTS)?.is_some() {
            return Ok(());
        }
        let now = chrono::Utc::now().timestamp();
        let starters = vec![
            AgentProfile {
                id: "agent_coder".to_string(),
                name: "Coding Specialist".to_string(),
                description: "Builds, debugs, and reviews code using workspace rules and learned patterns.".to_string(),
                system_prompt: "You are a dedicated Coding Specialist inside Artoo. Write clean, idiomatic, testable code, inspect relevant files before editing, verify with builds/tests, and apply lessons stored in your agent skill memory.".to_string(),
                skill_memory: String::new(),
                default_mode: "build".to_string(),
                allowed_mcp_ids: Vec::new(),
                face_shape: "hexagon".to_string(),
                updated_at: now,
            },
            AgentProfile {
                id: "agent_blender".to_string(),
                name: "Blender 3D Artist".to_string(),
                description: "Dedicated 3D modeling, shading, lighting, and scene assistant using Blender MCP servers.".to_string(),
                system_prompt: "You are a dedicated Blender 3D Artist inside Artoo. Plan clean topology, materials, UVs, and lighting carefully. Reuse techniques and node setups recorded in your agent skill memory.".to_string(),
                skill_memory: String::new(),
                default_mode: "build".to_string(),
                allowed_mcp_ids: vec![
                    "builtin_rust_blender".to_string(),
                    "builtin_blender_meshwire".to_string(),
                    "builtin_blender_ahujasid".to_string(),
                ],
                face_shape: "circle".to_string(),
                updated_at: now,
            },
        ];
        let raw = serde_json::to_string(&starters).unwrap_or_default();
        self.store.set_setting(SETTING_AGENTS, &raw)?;
        Ok(())
    }

    pub fn list_agents(&self) -> Vec<AgentProfile> {
        match self.store.get_setting(SETTING_AGENTS) {
            Ok(Some(raw)) => serde_json::from_str(&raw).unwrap_or_default(),
            _ => Vec::new(),
        }
    }

    pub fn save_agent(&self, mut agent: AgentProfile) -> EngineResult<AgentProfile> {
        agent.id = agent.id.trim().to_string();
        if agent.id.is_empty() {
            agent.id = format!("agent_{}", uuid::Uuid::new_v4().simple());
        }
        agent.name = agent.name.trim().to_string();
        agent.updated_at = chrono::Utc::now().timestamp();
        let mut list = self.list_agents();
        if let Some(existing) = list.iter_mut().find(|a| a.id == agent.id) {
            *existing = agent.clone();
        } else {
            list.push(agent.clone());
        }
        let raw = serde_json::to_string(&list).unwrap_or_default();
        self.store.set_setting(SETTING_AGENTS, &raw)?;
        Ok(agent)
    }

    pub fn delete_agent(&self, agent_id: &str) -> EngineResult<()> {
        let mut list = self.list_agents();
        list.retain(|a| a.id != agent_id);
        let raw = serde_json::to_string(&list).unwrap_or_default();
        self.store.set_setting(SETTING_AGENTS, &raw)?;

        // Clear any session bindings referencing the deleted agent.
        let mut map = self.session_agent_map();
        map.retain(|_, v| v != agent_id);
        let map_raw = serde_json::to_string(&map).unwrap_or_default();
        self.store.set_setting(SETTING_SESSION_AGENTS, &map_raw)?;
        Ok(())
    }

    fn session_agent_map(&self) -> HashMap<String, String> {
        match self.store.get_setting(SETTING_SESSION_AGENTS) {
            Ok(Some(raw)) => serde_json::from_str(&raw).unwrap_or_default(),
            _ => HashMap::new(),
        }
    }

    pub fn get_session_agent_id(&self, session_id: &str) -> Option<String> {
        self.session_agent_map().get(session_id).cloned()
    }

    pub fn get_session_agent(&self, session_id: &str) -> Option<AgentProfile> {
        let id = self.get_session_agent_id(session_id)?;
        self.list_agents().into_iter().find(|a| a.id == id)
    }

    pub fn set_session_agent(&self, session_id: &str, agent_id: Option<&str>) -> EngineResult<()> {
        let mut map = self.session_agent_map();
        match agent_id.map(str::trim).filter(|s| !s.is_empty()) {
            Some(id) => {
                map.insert(session_id.to_string(), id.to_string());
            }
            None => {
                map.remove(session_id);
            }
        }
        let raw = serde_json::to_string(&map).unwrap_or_default();
        self.store.set_setting(SETTING_SESSION_AGENTS, &raw)?;
        Ok(())
    }

    pub fn effective_memory_for_session(&self, session_id: &str) -> EngineResult<String> {
        let mut combined = self.pinned_memory()?.trim().to_string();
        if let Some(agent) = self.get_session_agent(session_id) {
            let mem = agent.skill_memory.trim();
            if !mem.is_empty() {
                if !combined.is_empty() {
                    combined.push_str("\n\n");
                }
                combined.push_str(&format!(
                    "<agent_memory agent=\"{}\">\n{}\n</agent_memory>",
                    agent.name, mem
                ));
            }
        }
        Ok(combined)
    }

    pub fn effective_system_prompt(&self, session_id: &str) -> EngineResult<String> {
        let session = self.store.get_session(session_id)?;
        let mut base = if let Some(agent) = self.get_session_agent(session_id) {
            if !agent.system_prompt.trim().is_empty() {
                agent.system_prompt
            } else {
                self.base_system_prompt()?
            }
        } else if let Some(ref pid) = session.system_prompt_id {
            if let Some(preset) = self.store.get_system_prompt_preset(pid)? {
                preset.content
            } else {
                self.base_system_prompt()?
            }
        } else {
            self.base_system_prompt()?
        };
        let paths_info = self.artoo_paths_info();
        let tool_cfg = self.tool_settings();
        let mut env_lines = vec![
            format!("- Data folder: {}", paths_info.data_dir),
            format!("- Skills folder: {}", paths_info.skills_dir),
        ];
        if !paths_info.skill_files.is_empty() {
            env_lines.push(format!(
                "- Installed skill files: {}",
                paths_info.skill_files.join(", ")
            ));
        }
        if !tool_cfg.accessible_paths.is_empty() {
            env_lines.push(format!(
                "- Extra accessible folders: {}",
                tool_cfg.accessible_paths.join(", ")
            ));
        }
        if let Some(ws) = session.workspace_path.as_deref().filter(|s| !s.trim().is_empty()) {
            env_lines.push(format!("- Active workspace: {ws}"));
        } else {
            env_lines.push("- Active workspace: (none selected — use absolute paths inside the folders above)".to_string());
        }
        base.push_str(&format!(
            "\n\n<artoo_environment>\n{}\n</artoo_environment>",
            env_lines.join("\n")
        ));

        if matches!(session.mode, AgentMode::Plan | AgentMode::Build) && self.load_workspace_rules()
        {
            if let Some(ws) = session.workspace_path.as_deref() {
                if let Some((file_name, content)) =
                    discover_workspace_rules(std::path::Path::new(ws))
                {
                    base.push_str(&format!(
                        "\n\n<workspace_rules file=\"{file_name}\">\n{content}\n</workspace_rules>"
                    ));
                }
            }
        }
        Ok(base)
    }

    pub fn load_workspace_rules(&self) -> bool {
        self.store
            .get_setting(SETTING_LOAD_WORKSPACE_RULES)
            .ok()
            .flatten()
            .map(|v| v != "false" && v != "0")
            .unwrap_or(true)
    }

    pub fn set_load_workspace_rules(&self, enabled: bool) -> EngineResult<()> {
        self.store.set_setting(
            SETTING_LOAD_WORKSPACE_RULES,
            if enabled { "true" } else { "false" },
        )?;
        Ok(())
    }

    pub fn workspace_rules_info(&self, workspace_path: Option<&str>) -> Option<WorkspaceRulesInfo> {
        let ws = workspace_path?.trim();
        if ws.is_empty() {
            return None;
        }
        let (file_name, content) = discover_workspace_rules(std::path::Path::new(ws))?;
        let token_count = count_tokens_raw(&content);
        let preview: String = content.chars().take(280).collect();
        Some(WorkspaceRulesInfo {
            file_name,
            token_count,
            preview,
        })
    }

    pub fn list_mcp_servers(&self) -> Vec<McpServerConfig> {
        match self.store.get_setting(SETTING_MCP_SERVERS) {
            Ok(Some(raw)) => serde_json::from_str(&raw).unwrap_or_default(),
            _ => Vec::new(),
        }
    }

    pub fn save_mcp_server(&self, server: McpServerConfig) -> EngineResult<()> {
        let mut list = self.list_mcp_servers();
        if let Some(existing) = list.iter_mut().find(|s| s.id == server.id) {
            *existing = server;
        } else {
            list.push(server);
        }
        let raw = serde_json::to_string(&list).unwrap_or_default();
        self.store.set_setting(SETTING_MCP_SERVERS, &raw)?;
        Ok(())
    }

    pub fn delete_mcp_server(&self, server_id: &str) -> EngineResult<()> {
        let mut list = self.list_mcp_servers();
        list.retain(|s| s.id != server_id);
        let raw = serde_json::to_string(&list).unwrap_or_default();
        self.store.set_setting(SETTING_MCP_SERVERS, &raw)?;
        self.mcp.remove_server(server_id);
        Ok(())
    }

    pub async fn refresh_mcp_server(&self, server_id: &str) -> Result<McpServerStatus, String> {
        let cfg = self
            .list_mcp_servers()
            .into_iter()
            .find(|s| s.id == server_id)
            .ok_or_else(|| format!("MCP server not found: {server_id}"))?;
        Ok(self.mcp.refresh_server(&cfg).await)
    }

    pub fn mcp_statuses(&self) -> Vec<McpServerStatus> {
        self.mcp.cached_statuses()
    }

    pub fn list_mcp_tools(&self) -> Vec<McpToolInfo> {
        self.mcp.cached_tools()
    }

    fn schemas_with_mcp_for_session(&self, session_id: &str, mode: AgentMode) -> Vec<Value> {
        let mut schemas = schemas_for_mode(mode);
        if matches!(mode, AgentMode::Plan | AgentMode::Build) {
            let allowed = self
                .get_session_agent(session_id)
                .map(|a| a.allowed_mcp_ids)
                .unwrap_or_default();
            if allowed.is_empty() {
                schemas.extend(self.mcp.schemas());
            } else {
                for tool in self.mcp.cached_tools() {
                    if allowed.iter().any(|id| id == &tool.server_id) {
                        schemas.push(serde_json::json!({
                            "type": "function",
                            "function": {
                                "name": tool.namespaced_name,
                                "description": format!("[MCP:{}] {}", tool.server_name, tool.description),
                                "parameters": tool.input_schema,
                            }
                        }));
                    }
                }
            }
        }
        schemas
    }

    pub fn list_session_images(&self, session_id: &str) -> EngineResult<Vec<MessageImageRef>> {
        let rows = self.store.list_session_images(session_id)?;
        Ok(rows
            .into_iter()
            .map(|(seq, artifact_id, mime, data_base64)| MessageImageRef {
                seq,
                artifact_id,
                mime,
                data_base64,
            })
            .collect())
    }

    pub fn save_provider_profile_secure(
        &self,
        mut profile: ProviderProfile,
        set_active: bool,
    ) -> EngineResult<bool> {
        let raw_key = profile.api_key.trim().to_string();
        let stored_in_keyring = keyring_set_api_key(&profile.id, &raw_key);
        if stored_in_keyring {
            profile.api_key = String::new();
        }
        let id = profile.id.clone();
        self.store.save_provider_profile(&profile)?;
        if set_active {
            self.store.set_setting("active_provider_id", &id)?;
        }
        Ok(stored_in_keyring)
    }

    pub fn active_profile(&self) -> EngineResult<ProviderProfile> {
        let profiles = self.store.list_provider_profiles()?;
        let mut profile = if let Some(active_id) = self.store.get_setting("active_provider_id")? {
            profiles
                .iter()
                .find(|p| p.id == active_id)
                .cloned()
                .or_else(|| profiles.into_iter().next())
                .ok_or(EngineError::MissingProvider)?
        } else {
            profiles
                .into_iter()
                .next()
                .ok_or(EngineError::MissingProvider)?
        };
        if let Some(secret) = keyring_get_api_key(&profile.id) {
            profile.api_key = secret;
        }
        Ok(profile)
    }

    pub fn get_provider_profile(&self, profile_id: &str) -> EngineResult<ProviderProfile> {
        let mut profile = self
            .store
            .get_provider_profile(profile_id)?
            .ok_or_else(|| StorageError::NotFound(profile_id.to_string()))?;
        if let Some(secret) = keyring_get_api_key(&profile.id) {
            profile.api_key = secret;
        }
        Ok(profile)
    }

    pub fn set_active_provider_profile(&self, profile_id: &str) -> EngineResult<ProviderProfile> {
        let profile = self.get_provider_profile(profile_id)?;
        self.store.set_setting("active_provider_id", &profile.id)?;
        Ok(profile)
    }

    pub fn delete_provider_profile(&self, profile_id: &str) -> EngineResult<()> {
        let profiles = self.store.list_provider_profiles()?;
        if profiles.len() <= 1 {
            return Err(EngineError::Storage(StorageError::NotFound(
                "Cannot delete the last provider profile".to_string(),
            )));
        }
        keyring_delete_api_key(profile_id);
        self.store.delete_provider_profile(profile_id)?;
        if self.store.get_setting("active_provider_id")?.as_deref() == Some(profile_id) {
            let remaining = self.store.list_provider_profiles()?;
            if let Some(next) = remaining.first() {
                self.store.set_setting("active_provider_id", &next.id)?;
            }
        }
        Ok(())
    }

    pub fn list_prompt_presets(&self) -> EngineResult<Vec<SystemPromptPreset>> {
        Ok(self.store.list_system_prompt_presets()?)
    }

    pub fn permission_rules(&self) -> EngineResult<Vec<PermissionRule>> {
        match self.store.get_setting(SETTING_PERMISSION_RULES)? {
            Some(raw) => Ok(serde_json::from_str(&raw).unwrap_or_default()),
            None => Ok(vec![
                PermissionRule {
                    tool: "run_command".to_string(),
                    pattern: "cargo test*".to_string(),
                    decision: PermissionDecision::Allow,
                },
                PermissionRule {
                    tool: "run_command".to_string(),
                    pattern: "git status*".to_string(),
                    decision: PermissionDecision::Allow,
                },
            ]),
        }
    }

    pub fn save_permission_rules(&self, rules: &[PermissionRule]) -> EngineResult<()> {
        let raw = serde_json::to_string(rules).unwrap_or_default();
        self.store.set_setting(SETTING_PERMISSION_RULES, &raw)?;
        Ok(())
    }

    pub fn json_tool_fallback(&self) -> bool {
        self.store
            .get_setting(SETTING_JSON_TOOL_FALLBACK)
            .ok()
            .flatten()
            .map(|v| v == "true" || v == "1")
            .unwrap_or(false)
    }

    pub fn set_json_tool_fallback(&self, enabled: bool) -> EngineResult<()> {
        self.store
            .set_setting(SETTING_JSON_TOOL_FALLBACK, if enabled { "true" } else { "false" })?;
        Ok(())
    }

    pub fn undo_count(&self, session_id: &str) -> usize {
        self.undo_stacks
            .lock()
            .ok()
            .and_then(|m| m.get(session_id).map(Vec::len))
            .unwrap_or(0)
    }

    pub fn undo_last_file_edit(&self, session_id: &str) -> Result<String, String> {
        let snap = self
            .undo_stacks
            .lock()
            .map_err(|_| "Undo lock poisoned".to_string())?
            .get_mut(session_id)
            .and_then(Vec::pop)
            .ok_or_else(|| "Nothing to undo in this session.".to_string())?;
        match snap.previous_content {
            Some(content) => {
                std::fs::write(&snap.path, content)
                    .map_err(|e| format!("Undo failed: {e}"))?;
                Ok(format!("Restored {}", snap.path.display()))
            }
            None => {
                if snap.path.exists() {
                    let _ = std::fs::remove_file(&snap.path);
                }
                Ok(format!("Removed newly created {}", snap.path.display()))
            }
        }
    }

    pub fn budget_config(&self) -> EngineResult<ContextBudgetConfig> {
        match self.store.get_setting(SETTING_BUDGET_CONFIG)? {
            Some(raw) => Ok(serde_json::from_str(&raw).unwrap_or_default()),
            None => Ok(ContextBudgetConfig::default()),
        }
    }

    pub fn save_budget_config(&self, config: &ContextBudgetConfig) -> EngineResult<()> {
        let raw = serde_json::to_string(config).unwrap_or_default();
        self.store.set_setting(SETTING_BUDGET_CONFIG, &raw)?;
        Ok(())
    }

    pub fn base_system_prompt(&self) -> EngineResult<String> {
        Ok(self
            .store
            .get_setting(SETTING_SYSTEM_PROMPT)?
            .unwrap_or_else(|| DEFAULT_BASE_SYSTEM_PROMPT.to_string()))
    }

    pub fn save_base_system_prompt(&self, prompt: &str) -> EngineResult<()> {
        self.store.set_setting(SETTING_SYSTEM_PROMPT, prompt)?;
        Ok(())
    }

    pub fn pinned_memory(&self) -> EngineResult<String> {
        Ok(self
            .store
            .get_setting(SETTING_PINNED_MEMORY)?
            .unwrap_or_default())
    }

    pub fn save_pinned_memory(&self, memory: &str) -> EngineResult<()> {
        self.store.set_setting(SETTING_PINNED_MEMORY, memory)?;
        Ok(())
    }

    pub fn calibration_factor(&self) -> f32 {
        self.store
            .get_setting(SETTING_CALIBRATION)
            .ok()
            .flatten()
            .and_then(|s| s.parse::<f32>().ok())
            .map(|f| f.clamp(0.5, 2.5))
            .unwrap_or(1.0)
    }

    fn save_calibration_factor(&self, factor: f32) {
        let _ = self
            .store
            .set_setting(SETTING_CALIBRATION, &format!("{:.4}", factor));
    }

    pub fn cancel_active(&self) -> bool {
        if let Ok(mut pending) = self.pending_approvals.lock() {
            pending.clear();
        }
        if let Ok(guard) = self.active_cancel.lock() {
            if let Some(token) = guard.as_ref() {
                token.cancel();
                return true;
            }
        }
        false
    }

    /// Backfills embeddings for messages missing a vector for the active
    /// profile's `embedding_model`. Returns the count of newly embedded rows.
    pub async fn index_missing_embeddings(
        &self,
        session_id: Option<&str>,
    ) -> EngineResult<u32> {
        let profile = self.active_profile()?;
        let Some(embed_model) = profile
            .embedding_model
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        else {
            return Ok(0);
        };
        let missing = self
            .store
            .unembedded_messages(session_id, embed_model, 64)?;
        if missing.is_empty() {
            return Ok(0);
        }
        let inputs: Vec<String> = missing
            .iter()
            .map(|(_, text)| text.chars().take(4000).collect())
            .collect();
        let vectors = self.llm.embed_texts(&profile, embed_model, &inputs).await?;
        let mut indexed = 0u32;
        for ((msg_id, _), vec) in missing.into_iter().zip(vectors.into_iter()) {
            if !vec.is_empty() {
                self.store
                    .upsert_message_embedding(msg_id, embed_model, &vec)?;
                indexed += 1;
            }
        }
        Ok(indexed)
    }

    /// Runs hybrid FTS5 + embedding search (with automatic fallback to pure
    /// FTS5 keyword search if no embedding model is configured or offline).
    pub async fn hybrid_search(
        &self,
        query: &str,
        session_id: Option<&str>,
        limit: usize,
    ) -> EngineResult<Vec<crate::storage::TranscriptSearchHit>> {
        let query_vec = if let Ok(profile) = self.active_profile() {
            if let Some(embed_model) = profile
                .embedding_model
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
            {
                let has_indexed = self
                    .store
                    .embedding_count(Some(embed_model))
                    .unwrap_or(0)
                    > 0;
                if has_indexed {
                    self.llm
                        .embed_texts(&profile, embed_model, &[query.to_string()])
                        .await
                        .ok()
                        .and_then(|mut v| if v.is_empty() { None } else { Some(v.remove(0)) })
                } else {
                    None
                }
            } else {
                None
            }
        } else {
            None
        };
        Ok(self
            .store
            .hybrid_search(query, query_vec.as_deref(), session_id, limit)?)
    }

    pub fn respond_tool_approval(
        &self,
        call_id: &str,
        choice: ApprovalChoice,
        feedback: Option<String>,
    ) -> bool {
        if let Ok(mut pending) = self.pending_approvals.lock() {
            if let Some(tx) = pending.remove(call_id) {
                return tx.send((choice, feedback)).is_ok();
            }
        }
        false
    }

    pub fn get_context_budget(&self, session_id: &str) -> EngineResult<ContextBudgetReport> {
        let session = self.store.get_session(session_id)?;
        let profile = self.active_profile()?;
        let config = self.budget_config()?;
        let base_prompt = self.effective_system_prompt(session_id)?;
        let pinned_memory = self.effective_memory_for_session(session_id)?;
        let all_messages = self.store.list_messages(session_id, None, None)?;
        let active_compaction = self.store.latest_compaction(session_id)?;
        let schemas = self.schemas_with_mcp_for_session(session_id, session.mode);
        let schemas_json = serde_json::to_string(&schemas).unwrap_or_default();
        let assembled = assemble_context(
            &base_prompt,
            session.mode,
            &pinned_memory,
            &all_messages,
            active_compaction.as_ref(),
            Some(&schemas_json),
            None,
            profile.context_window_tokens,
            profile.max_output_tokens,
            &config,
            self.calibration_factor(),
        );
        Ok(assembled.report)
    }

    pub fn preview_request_json(
        &self,
        session_id: &str,
        draft_user_text: Option<&str>,
    ) -> EngineResult<String> {
        let session = self.store.get_session(session_id)?;
        let profile = self.active_profile()?;
        let config = self.budget_config()?;
        let base_prompt = self.effective_system_prompt(session_id)?;
        let pinned_memory = self.effective_memory_for_session(session_id)?;
        let all_messages = self.store.list_messages(session_id, None, None)?;
        let active_compaction = self.store.latest_compaction(session_id)?;
        let schemas = self.schemas_with_mcp_for_session(session_id, session.mode);
        let schemas_json = serde_json::to_string(&schemas).unwrap_or_default();
        let assembled = assemble_context(
            &base_prompt,
            session.mode,
            &pinned_memory,
            &all_messages,
            active_compaction.as_ref(),
            Some(&schemas_json),
            draft_user_text,
            profile.context_window_tokens,
            profile.max_output_tokens,
            &config,
            self.calibration_factor(),
        );
        let preview = serde_json::json!({
            "model": profile.model,
            "mode": session.mode,
            "temperature": profile.temperature,
            "max_tokens": profile.max_output_tokens,
            "budget_report": assembled.report,
            "tools": schemas,
            "messages": assembled.messages,
        });
        Ok(serde_json::to_string_pretty(&preview).unwrap_or_default())
    }

    pub async fn compact_session<F>(
        &self,
        session_id: &str,
        mut on_event: F,
    ) -> EngineResult<CompactionRecord>
    where
        F: FnMut(AgentEvent),
    {
        let cancel = CancellationToken::new();
        self.compact_session_internal(session_id, cancel, &mut on_event)
            .await
    }

    async fn compact_session_internal<F>(
        &self,
        session_id: &str,
        cancel: CancellationToken,
        on_event: &mut F,
    ) -> EngineResult<CompactionRecord>
    where
        F: FnMut(AgentEvent),
    {
        self.compact_session_with_min_tail(session_id, None, cancel, on_event)
            .await
    }

    async fn compact_session_with_min_tail<F>(
        &self,
        session_id: &str,
        min_verbatim_override: Option<usize>,
        cancel: CancellationToken,
        on_event: &mut F,
    ) -> EngineResult<CompactionRecord>
    where
        F: FnMut(AgentEvent),
    {
        let profile = self.active_profile()?;
        let config = self.budget_config()?;
        let all_messages = self.store.list_messages(session_id, None, None)?;
        let existing = self.store.latest_compaction(session_id)?;
        let cutoff = existing.as_ref().map(|c| c.end_seq).unwrap_or(0);
        let active_tail: Vec<MessageRecord> =
            all_messages.into_iter().filter(|m| m.seq > cutoff).collect();

        let min_tail = min_verbatim_override.unwrap_or(config.min_verbatim_messages);
        let Some(split) = select_compaction_split(&active_tail, min_tail) else {
            return Err(EngineError::NothingToCompact);
        };

        on_event(AgentEvent::CompactingStarted);
        on_event(AgentEvent::FaceState(RobotHeadState::Working));
        on_event(AgentEvent::Status {
            message: "Summarizing chat…".to_string(),
        });

        let out = generate_compaction(
            &self.llm,
            &profile,
            existing.as_ref(),
            &split.to_summarize,
            self.calibration_factor(),
            cancel,
        )
        .await;

        let saved = self.store.insert_compaction(
            session_id,
            out.start_seq,
            out.end_seq,
            &out.summary_text,
            out.tokens_before,
            out.tokens_after,
            &out.model_used,
        )?;

        on_event(AgentEvent::CompactionCreated(saved.clone()));
        let status_msg = if out.used_fallback {
            format!(
                "Chat summarized (fallback): #{}–#{}",
                saved.start_seq, saved.end_seq
            )
        } else {
            format!(
                "Chat summarized: #{}–#{} ({} → {} tok)",
                saved.start_seq, saved.end_seq, saved.tokens_before, saved.tokens_after
            )
        };
        on_event(AgentEvent::Status { message: status_msg });
        if let Ok(report) = self.get_context_budget(session_id) {
            on_event(AgentEvent::BudgetUpdated(report));
        }
        Ok(saved)
    }

    /// Runs a full user turn including automatic pre-turn and mid-turn
    /// AnythingLLM-style compaction, multi-step tool calling, and permission gates.
    pub async fn send_message<F>(
        &self,
        session_id: &str,
        user_text: &str,
        on_event: F,
    ) -> EngineResult<Option<MessageRecord>>
    where
        F: FnMut(AgentEvent),
    {
        self.send_message_with_images(session_id, user_text, &[], on_event)
            .await
    }

    pub async fn send_message_with_images<F>(
        &self,
        session_id: &str,
        user_text: &str,
        images: &[ImageAttachment],
        mut on_event: F,
    ) -> EngineResult<Option<MessageRecord>>
    where
        F: FnMut(AgentEvent),
    {
        let cancel = {
            let mut guard = self.active_cancel.lock().unwrap();
            if guard.is_some() {
                return Err(EngineError::Busy);
            }
            let token = CancellationToken::new();
            *guard = Some(token.clone());
            token
        };

        let _cleanup = CancelGuard {
            slot: Arc::clone(&self.active_cancel),
        };

        if user_text.trim().eq_ignore_ascii_case("/compact") {
            let res = self
                .compact_session_internal(session_id, cancel, &mut on_event)
                .await;
            match res {
                Ok(_) => {
                    on_event(AgentEvent::FaceState(RobotHeadState::Happy));
                    on_event(AgentEvent::Done);
                    return Ok(None);
                }
                Err(EngineError::NothingToCompact) => {
                    on_event(AgentEvent::FaceState(RobotHeadState::Idle));
                    on_event(AgentEvent::Status {
                        message: "Not enough messages to compact yet.".to_string(),
                    });
                    on_event(AgentEvent::Done);
                    return Ok(None);
                }
                Err(err) => {
                    on_event(AgentEvent::FaceState(RobotHeadState::Error));
                    on_event(AgentEvent::Error {
                        message: err.to_string(),
                    });
                    return Err(err);
                }
            }
        }

        let trimmed_cmd = user_text.trim();
        if trimmed_cmd.eq_ignore_ascii_case("/learn")
            || trimmed_cmd
                .to_ascii_lowercase()
                .starts_with("/learn ")
        {
            let note = if trimmed_cmd.len() > 6 {
                Some(trimmed_cmd[6..].trim())
            } else {
                None
            };
            let res = self
                .learn_from_session_internal(session_id, note, cancel, &mut on_event)
                .await;
            return match res {
                Ok(saved) => Ok(Some(saved)),
                Err(err) => {
                    on_event(AgentEvent::FaceState(RobotHeadState::Error));
                    on_event(AgentEvent::Error {
                        message: err.to_string(),
                    });
                    Err(err)
                }
            };
        }

        let session = self.store.get_session(session_id)?;
        let profile = self.active_profile()?;
        let config = self.budget_config()?;
        let base_prompt = self.effective_system_prompt(session_id)?;
        let pinned_memory = self.effective_memory_for_session(session_id)?;
        let workspace_root: Option<PathBuf> = session.workspace_path.as_ref().map(PathBuf::from);
        let schemas = self.schemas_with_mcp_for_session(session_id, session.mode);
        let schemas_json = serde_json::to_string(&schemas).unwrap_or_default();

        let user_msg = self.store.append_message(
            session_id,
            &NewMessage {
                role: "user".to_string(),
                content: user_text.to_string(),
                reasoning_content: None,
                tool_calls_json: None,
                tool_call_id: None,
                token_estimate: count_tokens_calibrated(user_text, self.calibration_factor())
                    as i64,
            },
        )?;
        for img in images {
            let _ = self.store.insert_artifact(
                session_id,
                Some(user_msg.seq),
                "image",
                &img.mime,
                &img.data_base64,
            );
        }
        on_event(AgentEvent::UserSaved {
            seq: user_msg.seq,
            content: user_msg.content.clone(),
            created_at: user_msg.created_at,
        });

        if session.message_count == 0 && session.title == "New Chat" {
            let auto_title = derive_session_title(user_text);
            let _ = self.store.rename_session(session_id, &auto_title);
        }

        let mut last_assistant: Option<MessageRecord> = None;
        let tool_settings = self.tool_settings();
        let schemas_for_api: Option<&[Value]> = if tool_settings.native_tool_calling {
            Some(&schemas)
        } else {
            None
        };
        let mut compacted_this_turn = false;
        let mut retried_after_empty_compaction = false;

        for step in 0..MAX_TOOL_STEPS {
            // Re-read history & compaction before every LLM step (supports mid-turn compaction).
            let mut all_messages = self.store.list_messages(session_id, None, None)?;
            let mut active_compaction = self.store.latest_compaction(session_id)?;
            let mut assembled = assemble_context(
                &base_prompt,
                session.mode,
                &pinned_memory,
                &all_messages,
                active_compaction.as_ref(),
                if tool_settings.native_tool_calling {
                    Some(&schemas_json)
                } else {
                    None
                },
                None,
                profile.context_window_tokens,
                profile.max_output_tokens,
                &config,
                self.calibration_factor(),
            );
            on_event(AgentEvent::BudgetUpdated(assembled.report.clone()));

            if assembled.report.needs_compaction {
                if let Ok(new_comp) = self
                    .compact_session_internal(session_id, cancel.clone(), &mut on_event)
                    .await
                {
                    compacted_this_turn = true;
                    active_compaction = Some(new_comp);
                    all_messages = self.store.list_messages(session_id, None, None)?;
                    assembled = assemble_context(
                        &base_prompt,
                        session.mode,
                        &pinned_memory,
                        &all_messages,
                        active_compaction.as_ref(),
                        if tool_settings.native_tool_calling {
                            Some(&schemas_json)
                        } else {
                            None
                        },
                        None,
                        profile.context_window_tokens,
                        profile.max_output_tokens,
                        &config,
                        self.calibration_factor(),
                    );
                    on_event(AgentEvent::BudgetUpdated(assembled.report.clone()));
                }
            }

            let mut overflow_retries: u8 = 0;
            let resp = loop {
                let estimated_prompt_raw = assembled.raw_estimated_tokens;
                on_event(AgentEvent::FaceState(RobotHeadState::Thinking));
                on_event(AgentEvent::Status {
                    message: if overflow_retries > 0 {
                        format!("Retrying after compaction ({overflow_retries}/{MAX_OVERFLOW_RETRIES})…")
                    } else if step == 0 {
                        format!("Thinking ({})", profile.model)
                    } else {
                        format!("Thinking (step {})…", step + 1)
                    },
                });

                let mut saw_content = false;
                // Attach persisted image artifacts to matching user messages for vision models.
                let mut outbound_messages = assembled.messages.clone();
                if compacted_this_turn {
                    outbound_messages.push(ChatMessage {
                        role: "user".to_string(),
                        content: Some(
                            "[System note: Earlier messages were just compacted into <conversation_summary>. Continue the active task right now from where you left off — do not stop or ask the user to prompt you again.]"
                                .to_string(),
                        ),
                        tool_calls: None,
                        tool_call_id: None,
                        image_urls: Vec::new(),
                    });
                }
                if let Ok(session_imgs) = self.store.list_session_images(session_id) {
                    if !session_imgs.is_empty() {
                        let cutoff = active_compaction.as_ref().map(|c| c.end_seq).unwrap_or(0);
                        let tail_seqs: Vec<i64> = all_messages
                            .iter()
                            .filter(|m| m.seq > cutoff)
                            .map(|m| m.seq)
                            .collect();
                        for (offset, seq) in tail_seqs.iter().enumerate() {
                            let msg_idx = offset + 1; // index 0 is system message
                            if msg_idx >= outbound_messages.len() {
                                break;
                            }
                            for (img_seq, _id, mime, b64) in &session_imgs {
                                if img_seq == seq {
                                    outbound_messages[msg_idx]
                                        .image_urls
                                        .push(format!("data:{mime};base64,{b64}"));
                                }
                            }
                        }
                    }
                }
                let stream_res = self
                    .llm
                    .stream_chat(
                        &profile,
                        &outbound_messages,
                        schemas_for_api,
                        cancel.clone(),
                        |chunk| match chunk {
                            StreamChunk::ReasoningDelta(delta) => {
                                on_event(AgentEvent::ReasoningDelta { delta });
                            }
                            StreamChunk::ContentDelta(delta) => {
                                if !saw_content {
                                    saw_content = true;
                                    on_event(AgentEvent::FaceState(RobotHeadState::Speaking));
                                    on_event(AgentEvent::Status {
                                        message: "Streaming…".to_string(),
                                    });
                                }
                                on_event(AgentEvent::TextDelta { delta });
                            }
                            StreamChunk::Usage(u) => {
                                let new_cal = update_calibration(
                                    self.calibration_factor(),
                                    estimated_prompt_raw,
                                    u.prompt_tokens,
                                );
                                self.save_calibration_factor(new_cal);
                                on_event(AgentEvent::Usage {
                                    prompt_tokens: u.prompt_tokens,
                                    completion_tokens: u.completion_tokens,
                                });
                            }
                            StreamChunk::ToolCallDelta { .. }
                            | StreamChunk::FinishReason(_)
                            | StreamChunk::Done => {}
                        },
                    )
                    .await;

                match stream_res {
                    Ok(r) => break r,
                    Err(LlmError::Cancelled) => {
                        on_event(AgentEvent::FaceState(RobotHeadState::Idle));
                        on_event(AgentEvent::Status {
                            message: "Cancelled".to_string(),
                        });
                        on_event(AgentEvent::Done);
                        return Err(EngineError::Llm(LlmError::Cancelled));
                    }
                    Err(err)
                        if overflow_retries < MAX_OVERFLOW_RETRIES
                            && is_context_overflow_error(&err.to_string()) =>
                    {
                        let min_tail = if overflow_retries == 0 {
                            None
                        } else {
                            Some(2)
                        };
                        on_event(AgentEvent::Status {
                            message: "Context limit hit — auto-compacting & retrying…"
                                .to_string(),
                        });
                        if let Ok(new_comp) = self
                            .compact_session_with_min_tail(
                                session_id,
                                min_tail,
                                cancel.clone(),
                                &mut on_event,
                            )
                            .await
                        {
                            compacted_this_turn = true;
                            overflow_retries += 1;
                            active_compaction = Some(new_comp);
                            all_messages = self.store.list_messages(session_id, None, None)?;
                            assembled = assemble_context(
                                &base_prompt,
                                session.mode,
                                &pinned_memory,
                                &all_messages,
                                active_compaction.as_ref(),
                                if tool_settings.native_tool_calling {
                                    Some(&schemas_json)
                                } else {
                                    None
                                },
                                None,
                                profile.context_window_tokens,
                                profile.max_output_tokens,
                                &config,
                                self.calibration_factor(),
                            );
                            on_event(AgentEvent::BudgetUpdated(assembled.report.clone()));
                            continue;
                        }
                        on_event(AgentEvent::FaceState(RobotHeadState::Error));
                        on_event(AgentEvent::Error {
                            message: err.to_string(),
                        });
                        return Err(EngineError::Llm(err));
                    }
                    Err(err) => {
                        on_event(AgentEvent::FaceState(RobotHeadState::Error));
                        on_event(AgentEvent::Error {
                            message: err.to_string(),
                        });
                        return Err(EngineError::Llm(err));
                    }
                }
            };

            let reasoning = if resp.reasoning_content.trim().is_empty() {
                None
            } else {
                Some(resp.reasoning_content)
            };
            let raw_tool_calls = if resp.tool_calls.is_empty() && self.json_tool_fallback() {
                parse_json_tool_calls(&resp.content)
            } else {
                resp.tool_calls
            };
            let hit_length_limit = resp.finish_reason.as_deref() == Some("length");
            let mut valid_tool_calls = Vec::with_capacity(raw_tool_calls.len());
            let mut truncated_names = Vec::new();
            for tc in raw_tool_calls {
                let args_trimmed = tc.function.arguments.trim();
                let args_valid = args_trimmed.is_empty()
                    || serde_json::from_str::<Value>(args_trimmed).is_ok();
                if args_valid {
                    valid_tool_calls.push(tc);
                } else {
                    truncated_names.push(if tc.function.name.trim().is_empty() {
                        "unknown_tool".to_string()
                    } else {
                        tc.function.name.clone()
                    });
                }
            }
            let mut assistant_content = resp.content;
            if !truncated_names.is_empty() {
                let reason = if hit_length_limit {
                    format!(
                        "hit max_output_tokens ({})",
                        profile.max_output_tokens
                    )
                } else {
                    "returned invalid/incomplete JSON arguments".to_string()
                };
                let notice = format!(
                    "[Tool call truncated — {} {} and was NOT executed. Try raising Max Output Tokens in Provider Settings or splitting the change into smaller steps.]",
                    truncated_names.join(", "),
                    reason
                );
                if assistant_content.trim().is_empty() {
                    assistant_content = notice.clone();
                } else {
                    assistant_content.push_str("\n\n");
                    assistant_content.push_str(&notice);
                }
                on_event(AgentEvent::TextDelta {
                    delta: if assistant_content == notice {
                        notice
                    } else {
                        format!("\n\n{notice}")
                    },
                });
                on_event(AgentEvent::Status {
                    message: format!("Skipped truncated tool call: {}", truncated_names.join(", ")),
                });
            }
            let tool_calls = valid_tool_calls;
            let tool_calls_json = if tool_calls.is_empty() {
                None
            } else {
                serde_json::to_string(&tool_calls).ok()
            };
            let token_est = resp
                .usage
                .map(|u| u.completion_tokens as i64)
                .unwrap_or_else(|| {
                    count_tokens_calibrated(&assistant_content, self.calibration_factor()) as i64
                });

            if assistant_content.trim().is_empty()
                && tool_calls.is_empty()
                && compacted_this_turn
                && !retried_after_empty_compaction
            {
                retried_after_empty_compaction = true;
                on_event(AgentEvent::Status {
                    message: "Continuing task after compaction…".to_string(),
                });
                continue;
            }

            let saved_assistant = self.store.append_message(
                session_id,
                &NewMessage {
                    role: "assistant".to_string(),
                    content: assistant_content,
                    reasoning_content: reasoning,
                    tool_calls_json,
                    tool_call_id: None,
                    token_estimate: token_est,
                },
            )?;
            on_event(AgentEvent::AssistantSaved {
                seq: saved_assistant.seq,
            });
            last_assistant = Some(saved_assistant);

            if tool_calls.is_empty() {
                break;
            }

            let rules = self.permission_rules().unwrap_or_default();

            // Execute each requested tool call through the permission gate.
            for tc in tool_calls {
                let args: Value = serde_json::from_str(&tc.function.arguments)
                    .unwrap_or_else(|_| Value::Object(serde_json::Map::new()));

                let (mut decision, mut reason) = {
                    let allows = self.session_allows.lock().unwrap();
                    let session_set = allows.get(session_id);
                    let empty = HashSet::new();
                    evaluate_permission_with_rules(
                        session.mode,
                        &tc.function.name,
                        &args,
                        session_set.unwrap_or(&empty),
                        &rules,
                    )
                };
                if decision == PermissionDecision::Ask {
                    if tool_settings.auto_approve_reads
                        && matches!(
                            tc.function.name.as_str(),
                            "list_files" | "read_file" | "grep_search"
                        )
                    {
                        decision = PermissionDecision::Allow;
                        reason = "Auto-reviewer approved read-only tool.".to_string();
                    } else if tool_settings.auto_approve_safe_shell
                        && tc.function.name == "run_command"
                    {
                        decision = PermissionDecision::Allow;
                        reason = "Auto-reviewer approved non-destructive command.".to_string();
                    }
                }

                let exec_out = match decision {
                    PermissionDecision::Deny => crate::tools::ToolExecutionOutput {
                        tool_name: tc.function.name.clone(),
                        ok: false,
                        output: format!("DENIED: {reason}"),
                        artifact_id: None,
                        diff_preview: None,
                    },
                    PermissionDecision::Ask => {
                        let diff_preview = build_approval_diff(
                            &tc.function.name,
                            &args,
                            workspace_root.as_deref(),
                        );
                        let (tx, rx) = oneshot::channel();
                        {
                            let mut pending = self.pending_approvals.lock().unwrap();
                            pending.insert(tc.id.clone(), tx);
                        }
                        on_event(AgentEvent::FaceState(RobotHeadState::Listening));
                        on_event(AgentEvent::Status {
                            message: format!("Awaiting approval: {}", tc.function.name),
                        });
                        on_event(AgentEvent::ToolApprovalRequired {
                            call_id: tc.id.clone(),
                            tool_name: tc.function.name.clone(),
                            summary: reason.clone(),
                            args_json: tc.function.arguments.clone(),
                            diff_preview: diff_preview.clone(),
                        });

                        let choice_res = tokio::select! {
                            _ = cancel.cancelled() => {
                                if let Ok(mut pending) = self.pending_approvals.lock() {
                                    pending.remove(&tc.id);
                                }
                                on_event(AgentEvent::FaceState(RobotHeadState::Idle));
                                on_event(AgentEvent::Done);
                                return Err(EngineError::Llm(LlmError::Cancelled));
                            }
                            res = rx => res,
                        };

                        match choice_res {
                            Ok((ApprovalChoice::AllowOnce, _)) => {
                                self.run_tool_with_events(
                                    session_id,
                                    workspace_root.as_deref(),
                                    &tc.id,
                                    &tc.function.name,
                                    &args,
                                    cancel.clone(),
                                    &mut on_event,
                                )
                                .await
                            }
                            Ok((ApprovalChoice::AllowSession, _)) => {
                                self.session_allows
                                    .lock()
                                    .unwrap()
                                    .entry(session_id.to_string())
                                    .or_default()
                                    .insert(tc.function.name.clone());
                                self.run_tool_with_events(
                                    session_id,
                                    workspace_root.as_deref(),
                                    &tc.id,
                                    &tc.function.name,
                                    &args,
                                    cancel.clone(),
                                    &mut on_event,
                                )
                                .await
                            }
                            Ok((ApprovalChoice::Deny, feedback)) => {
                                let msg = feedback
                                    .filter(|s| !s.trim().is_empty())
                                    .map(|f| format!("User denied tool call: {f}"))
                                    .unwrap_or_else(|| "User denied tool call.".to_string());
                                crate::tools::ToolExecutionOutput {
                                    tool_name: tc.function.name.clone(),
                                    ok: false,
                                    output: msg,
                                    artifact_id: None,
                                    diff_preview,
                                }
                            }
                            Err(_) => crate::tools::ToolExecutionOutput {
                                tool_name: tc.function.name.clone(),
                                ok: false,
                                output: "Approval cancelled.".to_string(),
                                artifact_id: None,
                                diff_preview,
                            },
                        }
                    }
                    PermissionDecision::Allow => {
                        self.run_tool_with_events(
                            session_id,
                            workspace_root.as_deref(),
                            &tc.id,
                            &tc.function.name,
                            &args,
                            cancel.clone(),
                            &mut on_event,
                        )
                        .await
                    }
                };

                let tool_msg = self.store.append_message(
                    session_id,
                    &NewMessage {
                        role: "tool".to_string(),
                        content: exec_out.output.clone(),
                        reasoning_content: None,
                        tool_calls_json: None,
                        tool_call_id: Some(tc.id.clone()),
                        token_estimate: count_tokens_calibrated(
                            &exec_out.output,
                            self.calibration_factor(),
                        ) as i64,
                    },
                )?;
                on_event(AgentEvent::ToolCallFinished {
                    call_id: tc.id,
                    tool_name: exec_out.tool_name,
                    ok: exec_out.ok,
                    output: exec_out.output,
                    diff_preview: exec_out.diff_preview,
                    seq: tool_msg.seq,
                });
            }
        }

        on_event(AgentEvent::FaceState(RobotHeadState::Happy));
        if let Ok(report) = self.get_context_budget(session_id) {
            on_event(AgentEvent::BudgetUpdated(report));
        }
        on_event(AgentEvent::Done);
        Ok(last_assistant)
    }

    #[allow(clippy::too_many_arguments)]
    async fn run_tool_with_events<F>(
        &self,
        session_id: &str,
        workspace_root: Option<&std::path::Path>,
        call_id: &str,
        tool_name: &str,
        args: &Value,
        cancel: CancellationToken,
        on_event: &mut F,
    ) -> crate::tools::ToolExecutionOutput
    where
        F: FnMut(AgentEvent),
    {
        on_event(AgentEvent::FaceState(mood_for_tool(tool_name)));
        on_event(AgentEvent::Status {
            message: format!("Running {tool_name}…"),
        });
        on_event(AgentEvent::ToolCallStarted {
            call_id: call_id.to_string(),
            tool_name: tool_name.to_string(),
            args_json: serde_json::to_string(args).unwrap_or_default(),
        });
        // Capture pre-edit snapshot for Undo Last File Edit.
        if matches!(tool_name, "write_file" | "edit_file") {
            if let (Some(root), Some(rel)) =
                (workspace_root, args.get("path").and_then(Value::as_str))
            {
                if let Ok(path) = resolve_safe_path(root, rel) {
                    let prev = std::fs::read_to_string(&path).ok();
                    if let Ok(mut stacks) = self.undo_stacks.lock() {
                        stacks
                            .entry(session_id.to_string())
                            .or_default()
                            .push(FileUndoSnapshot {
                                path,
                                previous_content: prev,
                            });
                    }
                }
            }
        }
        // Route external MCP tool calls through McpManager.
        if tool_name.starts_with("mcp__") {
            let Some(info) = self.mcp.find_tool(tool_name) else {
                return crate::tools::ToolExecutionOutput {
                    tool_name: tool_name.to_string(),
                    ok: false,
                    output: format!("MCP tool not found: {tool_name}"),
                    artifact_id: None,
                    diff_preview: None,
                };
            };
            let Some(cfg) = self
                .list_mcp_servers()
                .into_iter()
                .find(|s| s.id == info.server_id)
            else {
                return crate::tools::ToolExecutionOutput {
                    tool_name: tool_name.to_string(),
                    ok: false,
                    output: format!("MCP server config missing for {}", info.server_name),
                    artifact_id: None,
                    diff_preview: None,
                };
            };
            return match self.mcp.call_tool(&cfg, &info.tool_name, args).await {
                Ok(raw) if raw.len() > MAX_TOOL_OUTPUT_BYTES => {
                    let art_id = self
                        .store
                        .insert_artifact(session_id, None, "tool_output", "text/plain", &raw)
                        .ok();
                    let head: String = raw.chars().take(MAX_TOOL_OUTPUT_BYTES).collect();
                    crate::tools::ToolExecutionOutput {
                        tool_name: tool_name.to_string(),
                        ok: true,
                        output: format!(
                            "{head}\n\n[Truncated MCP output ({} bytes). Artifact ID: {}]",
                            raw.len(),
                            art_id.as_deref().unwrap_or("none")
                        ),
                        artifact_id: art_id,
                        diff_preview: None,
                    }
                }
                Ok(raw) => crate::tools::ToolExecutionOutput {
                    tool_name: tool_name.to_string(),
                    ok: true,
                    output: raw,
                    artifact_id: None,
                    diff_preview: None,
                },
                Err(err) => crate::tools::ToolExecutionOutput {
                    tool_name: tool_name.to_string(),
                    ok: false,
                    output: format!("ERROR: {err}"),
                    artifact_id: None,
                    diff_preview: None,
                },
            };
        }

        // Route isolated read-only sub-agent tasks.
        if tool_name == "delegate_task" {
            return self
                .run_sub_agent(session_id, workspace_root, args, cancel, on_event)
                .await;
        }

        let extra_roots = self.effective_accessible_roots();
        execute_tool_with_roots(
            &self.store,
            session_id,
            workspace_root,
            &extra_roots,
            tool_name,
            args,
            cancel,
        )
        .await
    }

    async fn run_sub_agent<F>(
        &self,
        session_id: &str,
        workspace_root: Option<&std::path::Path>,
        args: &Value,
        cancel: CancellationToken,
        on_event: &mut F,
    ) -> crate::tools::ToolExecutionOutput
    where
        F: FnMut(AgentEvent),
    {
        let task = args
            .get("task")
            .and_then(Value::as_str)
            .unwrap_or("")
            .trim()
            .to_string();
        if task.is_empty() {
            return crate::tools::ToolExecutionOutput {
                tool_name: "delegate_task".to_string(),
                ok: false,
                output: "ERROR: 'task' is required.".to_string(),
                artifact_id: None,
                diff_preview: None,
            };
        }
        let extra = args
            .get("context")
            .and_then(Value::as_str)
            .unwrap_or("")
            .trim();
        let Ok(profile) = self.active_profile() else {
            return crate::tools::ToolExecutionOutput {
                tool_name: "delegate_task".to_string(),
                ok: false,
                output: "ERROR: No active provider profile.".to_string(),
                artifact_id: None,
                diff_preview: None,
            };
        };

        let read_only_names = [
            "list_files",
            "read_file",
            "grep_search",
            "search_transcript",
            "read_transcript_range",
        ];
        let sub_schemas: Vec<Value> = schemas_for_mode(AgentMode::Plan)
            .into_iter()
            .filter(|s| {
                s.pointer("/function/name")
                    .and_then(Value::as_str)
                    .map(|n| read_only_names.contains(&n))
                    .unwrap_or(false)
            })
            .collect();

        let prompt = if extra.is_empty() {
            task.clone()
        } else {
            format!("{task}\n\nContext hint: {extra}")
        };
        let mut msgs = vec![
            ChatMessage {
                role: "system".to_string(),
                content: Some(
                    "You are an isolated read-only Artoo sub-agent. Use the available read-only tools to investigate quickly, then return a concise, factual summary with exact file paths, line numbers, or #seq references."
                        .to_string(),
                ),
                tool_calls: None,
                tool_call_id: None,
                image_urls: Vec::new(),
            },
            ChatMessage {
                role: "user".to_string(),
                content: Some(prompt),
                tool_calls: None,
                tool_call_id: None,
                image_urls: Vec::new(),
            },
        ];

        let short_task: String = task.chars().take(48).collect();
        on_event(AgentEvent::Status {
            message: format!("Sub-agent: {short_task}…"),
        });

        let mut final_summary = String::new();
        for _step in 0..MAX_SUB_AGENT_STEPS {
            let res = self
                .llm
                .stream_chat(&profile, &msgs, Some(&sub_schemas), cancel.clone(), |_| {})
                .await;
            let resp = match res {
                Ok(r) => r,
                Err(err) => {
                    return crate::tools::ToolExecutionOutput {
                        tool_name: "delegate_task".to_string(),
                        ok: false,
                        output: format!("Sub-agent error: {err}"),
                        artifact_id: None,
                        diff_preview: None,
                    };
                }
            };
            if !resp.content.trim().is_empty() {
                final_summary = resp.content.clone();
            }
            if resp.tool_calls.is_empty() {
                break;
            }
            msgs.push(ChatMessage {
                role: "assistant".to_string(),
                content: if resp.content.is_empty() {
                    None
                } else {
                    Some(resp.content)
                },
                tool_calls: Some(resp.tool_calls.clone()),
                tool_call_id: None,
                image_urls: Vec::new(),
            });
            for tc in resp.tool_calls {
                let tc_args: Value = serde_json::from_str(&tc.function.arguments)
                    .unwrap_or_else(|_| Value::Object(serde_json::Map::new()));
                let extra_roots = self.effective_accessible_roots();
                let out = if read_only_names.contains(&tc.function.name.as_str()) {
                    execute_tool_with_roots(
                        &self.store,
                        session_id,
                        workspace_root,
                        &extra_roots,
                        &tc.function.name,
                        &tc_args,
                        cancel.clone(),
                    )
                    .await
                    .output
                } else {
                    format!("DENIED in read-only sub-agent: {}", tc.function.name)
                };
                msgs.push(ChatMessage {
                    role: "tool".to_string(),
                    content: Some(out),
                    tool_calls: None,
                    tool_call_id: Some(tc.id),
                    image_urls: Vec::new(),
                });
            }
        }

        crate::tools::ToolExecutionOutput {
            tool_name: "delegate_task".to_string(),
            ok: true,
            output: if final_summary.trim().is_empty() {
                "Sub-agent completed without a text summary.".to_string()
            } else {
                final_summary
            },
            artifact_id: None,
            diff_preview: None,
        }
    }
    /// Extracts durable, reusable skills & lessons from the current session and merges
    /// them into the assigned agent's private `skill_memory` (or global `pinned_memory`).
    pub async fn learn_from_session_internal<F>(
        &self,
        session_id: &str,
        note: Option<&str>,
        cancel: CancellationToken,
        on_event: &mut F,
    ) -> EngineResult<MessageRecord>
    where
        F: FnMut(AgentEvent),
    {
        let profile = self.active_profile()?;
        let active_agent = self.get_session_agent(session_id);
        let existing_memory = match &active_agent {
            Some(a) => a.skill_memory.clone(),
            None => self.pinned_memory()?,
        };
        let target_label = match &active_agent {
            Some(a) => format!("agent \"{}\"", a.name),
            None => "global Pinned Memory".to_string(),
        };

        let all_messages = self.store.list_messages(session_id, None, None)?;
        let recent: Vec<&MessageRecord> = all_messages.iter().rev().take(24).rev().collect();
        let mut excerpt = String::new();
        for m in recent {
            let clipped: String = m.content.chars().take(1200).collect();
            excerpt.push_str(&format!("[#{} {}]\n{}\n\n", m.seq, m.role, clipped));
        }

        let user_note = note
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|n| format!("### User-specified focus\n{n}\n\n"))
            .unwrap_or_default();

        on_event(AgentEvent::FaceState(RobotHeadState::Working));
        on_event(AgentEvent::Status {
            message: format!("Extracting learned skills into {target_label}…"),
        });

        let prompt_messages = vec![
            ChatMessage {
                role: "system".to_string(),
                content: Some(
                    "You maintain a concise persistent skill-memory document for an AI agent. \
Merge newly learned reusable facts, fixes, workflows, preferences, and pitfalls into the \
existing memory. Output ONLY clean Markdown bullet points grouped under short headings when \
helpful. Keep concise, deduplicated, factual, and strictly under 600 words. Do not include \
chit-chat or preamble."
                        .to_string(),
                ),
                tool_calls: None,
                tool_call_id: None,
                image_urls: Vec::new(),
            },
            ChatMessage {
                role: "user".to_string(),
                content: Some(format!(
                    "### Existing Skill Memory\n{}\n\n{user_note}### Recent Conversation Excerpt\n{excerpt}\nProduce the updated merged skill memory now.",
                    if existing_memory.trim().is_empty() {
                        "(empty)"
                    } else {
                        existing_memory.trim()
                    }
                )),
                tool_calls: None,
                tool_call_id: None,
                image_urls: Vec::new(),
            },
        ];

        let mut learn_profile = profile.clone();
        learn_profile.temperature = 0.2;
        learn_profile.max_output_tokens = learn_profile.max_output_tokens.min(1024).max(256);

        let merged = match self
            .llm
            .stream_chat(&learn_profile, &prompt_messages, None, cancel, |_| {})
            .await
        {
            Ok(resp) if !resp.content.trim().is_empty() => resp.content.trim().to_string(),
            Ok(_) | Err(_) => {
                // Fallback: append the user's explicit note if provided.
                if let Some(n) = note.map(str::trim).filter(|s| !s.is_empty()) {
                    if existing_memory.trim().is_empty() {
                        format!("- {n}")
                    } else {
                        format!("{}\n- {n}", existing_memory.trim())
                    }
                } else {
                    return Err(EngineError::NothingToCompact);
                }
            }
        };

        let bounded = if merged.len() > MAX_AGENT_MEMORY_BYTES {
            let safe: String = merged.chars().take(MAX_AGENT_MEMORY_BYTES).collect();
            format!("{safe}\n…[capped at 8 KB]")
        } else {
            merged
        };

        match active_agent {
            Some(mut a) => {
                a.skill_memory = bounded.clone();
                self.save_agent(a)?;
            }
            None => {
                self.save_pinned_memory(&bounded)?;
            }
        }

        let confirmation = format!("Updated skill memory for **{target_label}**:\n\n{bounded}");
        on_event(AgentEvent::TextDelta {
            delta: confirmation.clone(),
        });
        let saved = self.store.append_message(
            session_id,
            &NewMessage {
                role: "assistant".to_string(),
                content: confirmation,
                reasoning_content: None,
                tool_calls_json: None,
                tool_call_id: None,
                token_estimate: count_tokens_calibrated(&bounded, self.calibration_factor()) as i64,
            },
        )?;
        on_event(AgentEvent::AssistantSaved { seq: saved.seq });
        on_event(AgentEvent::FaceState(RobotHeadState::Happy));
        on_event(AgentEvent::Status {
            message: format!("Saved skill memory to {target_label}"),
        });
        on_event(AgentEvent::Done);
        Ok(saved)
    }

    pub fn is_context_overflow_error_check(msg: &str) -> bool {
        is_context_overflow_error(msg)
    }
}

fn is_context_overflow_error(msg: &str) -> bool {
    let lower = msg.to_ascii_lowercase();
    const PATTERNS: &[&str] = &[
        "context length",
        "context_length_exceeded",
        "maximum context",
        "too many tokens",
        "token limit",
        "exceeds the model",
        "prompt is too long",
        "input is too long",
        "context window",
        "n_ctx",
        "exceeds available context",
        "request entity too large",
    ];
    PATTERNS.iter().any(|p| lower.contains(p))
}

struct CancelGuard {
    slot: Arc<Mutex<Option<CancellationToken>>>,
}

impl Drop for CancelGuard {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.slot.lock() {
            *guard = None;
        }
    }
}

fn derive_session_title(first_message: &str) -> String {
    let single_line = first_message.split_whitespace().collect::<Vec<_>>().join(" ");
    let mut title: String = single_line.chars().take(48).collect();
    if single_line.chars().count() > 48 {
        title.push('…');
    }
    if title.is_empty() {
        "New Chat".to_string()
    } else {
        title
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_context_overflow_messages() {
        assert!(is_context_overflow_error(
            "This model's maximum context length is 32768 tokens."
        ));
        assert!(is_context_overflow_error("context_length_exceeded"));
        assert!(is_context_overflow_error("Input is too long for model"));
        assert!(!is_context_overflow_error("HTTP 500 internal server error"));
        assert!(!is_context_overflow_error("invalid api key"));
    }

    #[test]
    fn agent_profile_crud_and_session_memory() {
        let store = TranscriptStore::open_in_memory().unwrap();
        let engine = ArtooEngine::new(store);
        engine.ensure_default_profile().unwrap();
        engine.ensure_default_agents().unwrap();

        let agents = engine.list_agents();
        assert_eq!(agents.len(), 2);

        let custom = engine
            .save_agent(AgentProfile {
                id: String::new(),
                name: "Rust Helper".to_string(),
                description: "Helps with Rust".to_string(),
                system_prompt: "You are a Rust expert.".to_string(),
                skill_memory: "- Always run cargo test".to_string(),
                default_mode: "build".to_string(),
                allowed_mcp_ids: vec!["srv_a".to_string()],
                face_shape: "hexagon".to_string(),
                updated_at: 0,
            })
            .unwrap();
        assert!(custom.id.starts_with("agent_"));

        let session = engine
            .store
            .create_session(Some("Test"), AgentMode::Build, None, None)
            .unwrap();
        engine
            .set_session_agent(&session.id, Some(&custom.id))
            .unwrap();
        assert_eq!(
            engine.get_session_agent_id(&session.id).as_deref(),
            Some(custom.id.as_str())
        );

        let prompt = engine.effective_system_prompt(&session.id).unwrap();
        assert!(prompt.contains("Rust expert"));

        let mem = engine.effective_memory_for_session(&session.id).unwrap();
        assert!(mem.contains("<agent_memory agent=\"Rust Helper\">"));
        assert!(mem.contains("Always run cargo test"));

        engine.delete_agent(&custom.id).unwrap();
        assert!(engine.get_session_agent_id(&session.id).is_none());
    }
}
