//! Public API surface scanned by `flutter_rust_bridge_codegen`.
//!
//! Wire DTOs live in this module so `flutter_rust_bridge` generates rich,
//! pattern-matchable Dart sealed classes and enums rather than opaque pointers.

use std::sync::OnceLock;

use artoo_core::context::{count_tokens_calibrated, ContextBudgetConfig, ContextBudgetReport};
use artoo_core::engine::{
    AgentProfile, ArtooEngine, ArtooPathsInfo, ImageAttachment, MessageImageRef, ToolSettings,
    WorkspaceRulesInfo,
};
use artoo_core::mcp::{McpServerConfig, McpServerStatus, McpToolInfo};
use artoo_core::storage::{
    CompactionRecord, MessageRecord, ProviderProfile, SessionRecord, SystemPromptPreset,
    TranscriptSearchHit,
};
use artoo_core::tools::{ApprovalChoice, PermissionDecision, PermissionRule};
use artoo_core::{AgentEvent, AgentMode, RobotHeadState};

static ENGINE: OnceLock<ArtooEngine> = OnceLock::new();

fn engine() -> Result<&'static ArtooEngine, String> {
    if let Some(e) = ENGINE.get() {
        return Ok(e);
    }
    let created = ArtooEngine::open_default().map_err(|e| e.to_string())?;
    let _ = ENGINE.set(created);
    ENGINE
        .get()
        .ok_or_else(|| "Failed to initialize ArtooEngine".to_string())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ApiAgentMode {
    Chat,
    Plan,
    Build,
}

impl From<AgentMode> for ApiAgentMode {
    fn from(value: AgentMode) -> Self {
        match value {
            AgentMode::Chat => Self::Chat,
            AgentMode::Plan => Self::Plan,
            AgentMode::Build => Self::Build,
        }
    }
}

impl From<ApiAgentMode> for AgentMode {
    fn from(value: ApiAgentMode) -> Self {
        match value {
            ApiAgentMode::Chat => Self::Chat,
            ApiAgentMode::Plan => Self::Plan,
            ApiAgentMode::Build => Self::Build,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ApiRobotHeadState {
    Idle,
    Thinking,
    Searching,
    Listening,
    Speaking,
    Working,
    Happy,
    Error,
    Sleeping,
}

impl From<RobotHeadState> for ApiRobotHeadState {
    fn from(value: RobotHeadState) -> Self {
        match value {
            RobotHeadState::Idle => Self::Idle,
            RobotHeadState::Thinking => Self::Thinking,
            RobotHeadState::Searching => Self::Searching,
            RobotHeadState::Listening => Self::Listening,
            RobotHeadState::Speaking => Self::Speaking,
            RobotHeadState::Working => Self::Working,
            RobotHeadState::Happy => Self::Happy,
            RobotHeadState::Error => Self::Error,
            RobotHeadState::Sleeping => Self::Sleeping,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiSession {
    pub id: String,
    pub title: String,
    pub mode: ApiAgentMode,
    pub workspace_path: Option<String>,
    pub system_prompt_id: Option<String>,
    pub message_count: i64,
    pub created_at: i64,
    pub updated_at: i64,
}

impl From<SessionRecord> for ApiSession {
    fn from(s: SessionRecord) -> Self {
        Self {
            id: s.id,
            title: s.title,
            mode: s.mode.into(),
            workspace_path: s.workspace_path,
            system_prompt_id: s.system_prompt_id,
            message_count: s.message_count,
            created_at: s.created_at,
            updated_at: s.updated_at,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiPromptPreset {
    pub id: String,
    pub name: String,
    pub content: String,
    pub token_count: u32,
    pub updated_at: i64,
}

impl From<SystemPromptPreset> for ApiPromptPreset {
    fn from(p: SystemPromptPreset) -> Self {
        let token_count = artoo_core::context::count_tokens_raw(&p.content);
        Self {
            id: p.id,
            name: p.name,
            content: p.content,
            token_count,
            updated_at: p.updated_at,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ApiApprovalChoice {
    AllowOnce,
    AllowSession,
    Deny,
}

impl From<ApiApprovalChoice> for ApprovalChoice {
    fn from(value: ApiApprovalChoice) -> Self {
        match value {
            ApiApprovalChoice::AllowOnce => Self::AllowOnce,
            ApiApprovalChoice::AllowSession => Self::AllowSession,
            ApiApprovalChoice::Deny => Self::Deny,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ApiPermissionDecision {
    Allow,
    Ask,
    Deny,
}

impl From<PermissionDecision> for ApiPermissionDecision {
    fn from(v: PermissionDecision) -> Self {
        match v {
            PermissionDecision::Allow => Self::Allow,
            PermissionDecision::Ask => Self::Ask,
            PermissionDecision::Deny => Self::Deny,
        }
    }
}

impl From<ApiPermissionDecision> for PermissionDecision {
    fn from(v: ApiPermissionDecision) -> Self {
        match v {
            ApiPermissionDecision::Allow => Self::Allow,
            ApiPermissionDecision::Ask => Self::Ask,
            ApiPermissionDecision::Deny => Self::Deny,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiPermissionRule {
    pub tool: String,
    pub pattern: String,
    pub decision: ApiPermissionDecision,
}

impl From<PermissionRule> for ApiPermissionRule {
    fn from(r: PermissionRule) -> Self {
        Self {
            tool: r.tool,
            pattern: r.pattern,
            decision: r.decision.into(),
        }
    }
}

impl From<ApiPermissionRule> for PermissionRule {
    fn from(r: ApiPermissionRule) -> Self {
        Self {
            tool: r.tool,
            pattern: r.pattern,
            decision: r.decision.into(),
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiMessage {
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

impl From<MessageRecord> for ApiMessage {
    fn from(m: MessageRecord) -> Self {
        Self {
            seq: m.seq,
            session_id: m.session_id,
            role: m.role,
            content: m.content,
            reasoning_content: m.reasoning_content,
            tool_calls_json: m.tool_calls_json,
            tool_call_id: m.tool_call_id,
            token_estimate: m.token_estimate,
            pinned: m.pinned,
            created_at: m.created_at,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiCompaction {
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

impl From<CompactionRecord> for ApiCompaction {
    fn from(c: CompactionRecord) -> Self {
        Self {
            id: c.id,
            session_id: c.session_id,
            start_seq: c.start_seq,
            end_seq: c.end_seq,
            summary_text: c.summary_text,
            tokens_before: c.tokens_before,
            tokens_after: c.tokens_after,
            model_used: c.model_used,
            created_at: c.created_at,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiContextBudgetConfig {
    pub system_share: f32,
    pub tools_share: f32,
    pub memory_share: f32,
    pub summary_share: f32,
    pub tail_share: f32,
    pub safety_margin_share: f32,
    pub compaction_threshold: f32,
    pub min_verbatim_messages: u32,
}

impl From<ContextBudgetConfig> for ApiContextBudgetConfig {
    fn from(c: ContextBudgetConfig) -> Self {
        Self {
            system_share: c.system_share,
            tools_share: c.tools_share,
            memory_share: c.memory_share,
            summary_share: c.summary_share,
            tail_share: c.tail_share,
            safety_margin_share: c.safety_margin_share,
            compaction_threshold: c.compaction_threshold,
            min_verbatim_messages: c.min_verbatim_messages as u32,
        }
    }
}

impl From<ApiContextBudgetConfig> for ContextBudgetConfig {
    fn from(c: ApiContextBudgetConfig) -> Self {
        Self {
            system_share: c.system_share,
            tools_share: c.tools_share,
            memory_share: c.memory_share,
            summary_share: c.summary_share,
            tail_share: c.tail_share,
            safety_margin_share: c.safety_margin_share,
            compaction_threshold: c.compaction_threshold,
            min_verbatim_messages: c.min_verbatim_messages as usize,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiContextBudgetReport {
    pub total_context_window: u32,
    pub reserved_output_tokens: u32,
    pub safety_margin_tokens: u32,
    pub usable_input_budget: u32,
    pub system_tokens: u32,
    pub tools_tokens: u32,
    pub memory_tokens: u32,
    pub summary_tokens: u32,
    pub tail_tokens: u32,
    pub current_turn_tokens: u32,
    pub system_cap: u32,
    pub tools_cap: u32,
    pub memory_cap: u32,
    pub summary_cap: u32,
    pub tail_cap: u32,
    pub memory_truncated: bool,
    pub total_used_tokens: u32,
    pub fill_ratio: f32,
    pub compaction_threshold: f32,
    pub needs_compaction: bool,
    pub calibration_factor: f32,
    pub total_transcript_messages: u32,
    pub sent_verbatim_messages: u32,
    pub compacted_messages: u32,
    pub active_compaction_end_seq: Option<i64>,
}

impl From<ContextBudgetReport> for ApiContextBudgetReport {
    fn from(r: ContextBudgetReport) -> Self {
        Self {
            total_context_window: r.total_context_window,
            reserved_output_tokens: r.reserved_output_tokens,
            safety_margin_tokens: r.safety_margin_tokens,
            usable_input_budget: r.usable_input_budget,
            system_tokens: r.system_tokens,
            tools_tokens: r.tools_tokens,
            memory_tokens: r.memory_tokens,
            summary_tokens: r.summary_tokens,
            tail_tokens: r.tail_tokens,
            current_turn_tokens: r.current_turn_tokens,
            system_cap: r.system_cap,
            tools_cap: r.tools_cap,
            memory_cap: r.memory_cap,
            summary_cap: r.summary_cap,
            tail_cap: r.tail_cap,
            memory_truncated: r.memory_truncated,
            total_used_tokens: r.total_used_tokens,
            fill_ratio: r.fill_ratio,
            compaction_threshold: r.compaction_threshold,
            needs_compaction: r.needs_compaction,
            calibration_factor: r.calibration_factor,
            total_transcript_messages: r.total_transcript_messages as u32,
            sent_verbatim_messages: r.sent_verbatim_messages as u32,
            compacted_messages: r.compacted_messages as u32,
            active_compaction_end_seq: r.active_compaction_end_seq,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiSearchHit {
    pub session_id: String,
    pub session_title: String,
    pub seq: i64,
    pub role: String,
    pub snippet: String,
    pub rank: f64,
    pub match_source: String,
    pub created_at: i64,
}

impl From<TranscriptSearchHit> for ApiSearchHit {
    fn from(h: TranscriptSearchHit) -> Self {
        Self {
            session_id: h.session_id,
            session_title: h.session_title,
            seq: h.seq,
            role: h.role,
            snippet: h.snippet,
            rank: h.rank,
            match_source: h.match_source,
            created_at: h.created_at,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiProviderProfile {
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

impl From<ProviderProfile> for ApiProviderProfile {
    fn from(p: ProviderProfile) -> Self {
        Self {
            id: p.id,
            name: p.name,
            base_url: p.base_url,
            api_key: p.api_key,
            model: p.model,
            compaction_model: p.compaction_model,
            embedding_model: p.embedding_model,
            context_window_tokens: p.context_window_tokens,
            max_output_tokens: p.max_output_tokens,
            temperature: p.temperature,
        }
    }
}

impl From<ApiProviderProfile> for ProviderProfile {
    fn from(p: ApiProviderProfile) -> Self {
        Self {
            id: p.id,
            name: p.name,
            base_url: p.base_url,
            api_key: p.api_key,
            model: p.model,
            compaction_model: p.compaction_model,
            embedding_model: p.embedding_model,
            context_window_tokens: p.context_window_tokens,
            max_output_tokens: p.max_output_tokens,
            temperature: p.temperature,
        }
    }
}

#[derive(Debug, Clone)]
pub enum ApiAgentEvent {
    Status { message: String },
    FaceState { state: ApiRobotHeadState },
    UserSaved { seq: i64, content: String, created_at: i64 },
    CompactingStarted,
    CompactionCreated { compaction: ApiCompaction },
    BudgetUpdated { report: ApiContextBudgetReport },
    ToolCallStarted {
        call_id: String,
        tool_name: String,
        args_json: String,
    },
    ToolApprovalRequired {
        call_id: String,
        tool_name: String,
        summary: String,
        args_json: String,
        diff_preview: Option<String>,
    },
    ToolCallFinished {
        call_id: String,
        tool_name: String,
        ok: bool,
        output: String,
        diff_preview: Option<String>,
        seq: i64,
    },
    TextDelta { delta: String },
    ReasoningDelta { delta: String },
    Usage { prompt_tokens: u32, completion_tokens: u32 },
    AssistantSaved { seq: i64 },
    Error { message: String },
    Done,
}

impl From<AgentEvent> for ApiAgentEvent {
    fn from(value: AgentEvent) -> Self {
        match value {
            AgentEvent::Status { message } => Self::Status { message },
            AgentEvent::FaceState(state) => Self::FaceState {
                state: state.into(),
            },
            AgentEvent::UserSaved {
                seq,
                content,
                created_at,
            } => Self::UserSaved {
                seq,
                content,
                created_at,
            },
            AgentEvent::CompactingStarted => Self::CompactingStarted,
            AgentEvent::CompactionCreated(c) => Self::CompactionCreated {
                compaction: c.into(),
            },
            AgentEvent::BudgetUpdated(r) => Self::BudgetUpdated { report: r.into() },
            AgentEvent::ToolCallStarted {
                call_id,
                tool_name,
                args_json,
            } => Self::ToolCallStarted {
                call_id,
                tool_name,
                args_json,
            },
            AgentEvent::ToolApprovalRequired {
                call_id,
                tool_name,
                summary,
                args_json,
                diff_preview,
            } => Self::ToolApprovalRequired {
                call_id,
                tool_name,
                summary,
                args_json,
                diff_preview,
            },
            AgentEvent::ToolCallFinished {
                call_id,
                tool_name,
                ok,
                output,
                diff_preview,
                seq,
            } => Self::ToolCallFinished {
                call_id,
                tool_name,
                ok,
                output,
                diff_preview,
                seq,
            },
            AgentEvent::TextDelta { delta } => Self::TextDelta { delta },
            AgentEvent::ReasoningDelta { delta } => Self::ReasoningDelta { delta },
            AgentEvent::Usage {
                prompt_tokens,
                completion_tokens,
            } => Self::Usage {
                prompt_tokens,
                completion_tokens,
            },
            AgentEvent::AssistantSaved { seq } => Self::AssistantSaved { seq },
            AgentEvent::Error { message } => Self::Error { message },
            AgentEvent::Done => Self::Done,
        }
    }
}

pub fn engine_version() -> String {
    format!("artoo_core v{}", env!("CARGO_PKG_VERSION"))
}

pub fn init_engine() -> Result<String, String> {
    let e = engine()?;
    Ok(e.store.db_path().display().to_string())
}

pub fn create_session(
    title: Option<String>,
    mode: ApiAgentMode,
    workspace_path: Option<String>,
) -> Result<ApiSession, String> {
    let e = engine()?;
    e.store
        .create_session(title.as_deref(), mode.into(), workspace_path.as_deref(), None)
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn list_sessions() -> Result<Vec<ApiSession>, String> {
    let e = engine()?;
    e.store
        .list_sessions()
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub fn rename_session(session_id: String, title: String) -> Result<(), String> {
    let e = engine()?;
    e.store
        .rename_session(&session_id, &title)
        .map_err(|err| err.to_string())
}

pub fn set_session_mode(session_id: String, mode: ApiAgentMode) -> Result<(), String> {
    let e = engine()?;
    e.store
        .set_session_mode(&session_id, mode.into())
        .map_err(|err| err.to_string())
}

pub fn set_session_workspace(
    session_id: String,
    workspace_path: Option<String>,
) -> Result<(), String> {
    let e = engine()?;
    e.store
        .set_session_workspace(&session_id, workspace_path.as_deref())
        .map_err(|err| err.to_string())
}

pub fn set_session_system_prompt(
    session_id: String,
    preset_id: Option<String>,
) -> Result<(), String> {
    let e = engine()?;
    e.store
        .set_session_system_prompt(&session_id, preset_id.as_deref())
        .map_err(|err| err.to_string())
}

pub fn list_prompt_presets() -> Result<Vec<ApiPromptPreset>, String> {
    let e = engine()?;
    e.list_prompt_presets()
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub fn save_prompt_preset(
    id: Option<String>,
    name: String,
    content: String,
) -> Result<ApiPromptPreset, String> {
    let e = engine()?;
    e.store
        .save_system_prompt_preset(id.as_deref(), &name, &content)
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn delete_prompt_preset(preset_id: String) -> Result<(), String> {
    let e = engine()?;
    e.store
        .delete_system_prompt_preset(&preset_id)
        .map_err(|err| err.to_string())
}

pub fn respond_tool_approval(
    call_id: String,
    choice: ApiApprovalChoice,
    feedback: Option<String>,
) -> bool {
    match ENGINE.get() {
        Some(e) => e.respond_tool_approval(&call_id, choice.into(), feedback),
        None => false,
    }
}

pub fn get_permission_rules() -> Result<Vec<ApiPermissionRule>, String> {
    let e = engine()?;
    e.permission_rules()
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub fn save_permission_rules(rules: Vec<ApiPermissionRule>) -> Result<(), String> {
    let e = engine()?;
    let mapped: Vec<PermissionRule> = rules.into_iter().map(Into::into).collect();
    e.save_permission_rules(&mapped)
        .map_err(|err| err.to_string())
}

pub fn get_json_tool_fallback() -> Result<bool, String> {
    Ok(engine()?.json_tool_fallback())
}

pub fn set_json_tool_fallback(enabled: bool) -> Result<(), String> {
    engine()?
        .set_json_tool_fallback(enabled)
        .map_err(|err| err.to_string())
}

pub fn get_undo_count(session_id: String) -> Result<u32, String> {
    Ok(engine()?.undo_count(&session_id) as u32)
}

pub fn undo_last_file_edit(session_id: String) -> Result<String, String> {
    engine()?.undo_last_file_edit(&session_id)
}

pub fn delete_session(session_id: String) -> Result<(), String> {
    let e = engine()?;
    e.store
        .delete_session(&session_id)
        .map_err(|err| err.to_string())
}

pub fn set_message_pinned(session_id: String, seq: i64, pinned: bool) -> Result<(), String> {
    let e = engine()?;
    e.store
        .set_message_pinned(&session_id, seq, pinned)
        .map_err(|err| err.to_string())
}

pub fn fork_session_at(
    session_id: String,
    up_to_seq: i64,
    new_title: Option<String>,
) -> Result<ApiSession, String> {
    let e = engine()?;
    e.store
        .fork_session_at(&session_id, up_to_seq, new_title.as_deref())
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn delete_messages_from(session_id: String, from_seq: i64) -> Result<(), String> {
    let e = engine()?;
    e.store
        .delete_messages_from(&session_id, from_seq)
        .map_err(|err| err.to_string())
}

pub fn list_messages(
    session_id: String,
    limit: Option<i64>,
    before_seq: Option<i64>,
) -> Result<Vec<ApiMessage>, String> {
    let e = engine()?;
    e.store
        .list_messages(&session_id, limit, before_seq)
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub fn list_compactions(session_id: String) -> Result<Vec<ApiCompaction>, String> {
    let e = engine()?;
    e.store
        .list_compactions(&session_id)
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub fn update_compaction_summary(
    compaction_id: String,
    summary_text: String,
) -> Result<(), String> {
    let e = engine()?;
    let tokens_after = count_tokens_calibrated(&summary_text, e.calibration_factor()) as i64;
    e.store
        .update_compaction_summary(&compaction_id, &summary_text, tokens_after)
        .map_err(|err| err.to_string())
}

pub fn get_context_budget(session_id: String) -> Result<ApiContextBudgetReport, String> {
    let e = engine()?;
    e.get_context_budget(&session_id)
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn preview_request_json(
    session_id: String,
    draft_user_text: Option<String>,
) -> Result<String, String> {
    let e = engine()?;
    e.preview_request_json(&session_id, draft_user_text.as_deref())
        .map_err(|err| err.to_string())
}

pub fn get_budget_config() -> Result<ApiContextBudgetConfig, String> {
    let e = engine()?;
    e.budget_config()
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn save_budget_config(config: ApiContextBudgetConfig) -> Result<(), String> {
    let e = engine()?;
    e.save_budget_config(&config.into())
        .map_err(|err| err.to_string())
}

pub fn get_base_system_prompt() -> Result<String, String> {
    let e = engine()?;
    e.base_system_prompt().map_err(|err| err.to_string())
}

pub fn save_base_system_prompt(prompt: String) -> Result<(), String> {
    let e = engine()?;
    e.save_base_system_prompt(&prompt)
        .map_err(|err| err.to_string())
}

pub fn get_pinned_memory() -> Result<String, String> {
    let e = engine()?;
    e.pinned_memory().map_err(|err| err.to_string())
}

pub fn save_pinned_memory(memory: String) -> Result<(), String> {
    let e = engine()?;
    e.save_pinned_memory(&memory).map_err(|err| err.to_string())
}

pub async fn compact_session(
    session_id: String,
    sink: crate::frb_generated::StreamSink<ApiAgentEvent>,
) -> Result<ApiCompaction, String> {
    let e = engine()?;
    e.compact_session(&session_id, |ev| {
        let _ = sink.add(ev.into());
    })
    .await
    .map(Into::into)
    .map_err(|err| err.to_string())
}

pub async fn search_transcript(
    query: String,
    session_id: Option<String>,
    limit: Option<u32>,
) -> Result<Vec<ApiSearchHit>, String> {
    let e = engine()?;
    e.hybrid_search(&query, session_id.as_deref(), limit.unwrap_or(30) as usize)
        .await
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub async fn index_missing_embeddings(session_id: Option<String>) -> Result<u32, String> {
    let e = engine()?;
    e.index_missing_embeddings(session_id.as_deref())
        .await
        .map_err(|err| err.to_string())
}

pub fn get_embedding_count() -> Result<i64, String> {
    let e = engine()?;
    e.store
        .embedding_count(None)
        .map_err(|err| err.to_string())
}

pub fn export_session_json(session_id: String) -> Result<String, String> {
    let e = engine()?;
    e.store
        .export_session_json(&session_id)
        .map_err(|err| err.to_string())
}

pub fn export_session_markdown(session_id: String) -> Result<String, String> {
    let e = engine()?;
    e.store
        .export_session_markdown(&session_id)
        .map_err(|err| err.to_string())
}

pub fn import_session_json(json: String) -> Result<ApiSession, String> {
    let e = engine()?;
    e.store
        .import_session_json(&json)
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn list_provider_profiles() -> Result<Vec<ApiProviderProfile>, String> {
    let e = engine()?;
    e.store
        .list_provider_profiles()
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub fn get_active_provider_profile() -> Result<ApiProviderProfile, String> {
    let e = engine()?;
    e.active_profile()
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn get_provider_profile(profile_id: String) -> Result<ApiProviderProfile, String> {
    let e = engine()?;
    e.get_provider_profile(&profile_id)
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn set_active_provider_profile(profile_id: String) -> Result<ApiProviderProfile, String> {
    let e = engine()?;
    e.set_active_provider_profile(&profile_id)
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn delete_provider_profile(profile_id: String) -> Result<(), String> {
    let e = engine()?;
    e.delete_provider_profile(&profile_id)
        .map_err(|err| err.to_string())
}

/// Saves the provider profile and stores `api_key` inside the OS keyring
/// when available. Returns `true` if stored securely in the keyring.
pub fn save_provider_profile(profile: ApiProviderProfile, set_active: bool) -> Result<bool, String> {
    let e = engine()?;
    e.save_provider_profile_secure(profile.into(), set_active)
        .map_err(|err| err.to_string())
}

pub async fn fetch_models(profile: ApiProviderProfile) -> Result<Vec<String>, String> {
    let e = engine()?;
    e.llm
        .list_models(&profile.into())
        .await
        .map_err(|err| err.to_string())
}

#[derive(Debug, Clone)]
pub struct ApiWorkspaceRulesInfo {
    pub file_name: String,
    pub token_count: u32,
    pub preview: String,
}

impl From<WorkspaceRulesInfo> for ApiWorkspaceRulesInfo {
    fn from(w: WorkspaceRulesInfo) -> Self {
        Self {
            file_name: w.file_name,
            token_count: w.token_count,
            preview: w.preview,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiMcpServerConfig {
    pub id: String,
    pub name: String,
    pub transport: String,
    pub command: String,
    pub args: Vec<String>,
    pub url: String,
    pub enabled: bool,
}

impl From<McpServerConfig> for ApiMcpServerConfig {
    fn from(c: McpServerConfig) -> Self {
        Self {
            id: c.id,
            name: c.name,
            transport: c.transport,
            command: c.command,
            args: c.args,
            url: c.url,
            enabled: c.enabled,
        }
    }
}

impl From<ApiMcpServerConfig> for McpServerConfig {
    fn from(c: ApiMcpServerConfig) -> Self {
        Self {
            id: c.id,
            name: c.name,
            transport: c.transport,
            command: c.command,
            args: c.args,
            url: c.url,
            enabled: c.enabled,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiMcpServerStatus {
    pub server_id: String,
    pub name: String,
    pub connected: bool,
    pub tool_count: u32,
    pub last_error: Option<String>,
}

impl From<McpServerStatus> for ApiMcpServerStatus {
    fn from(s: McpServerStatus) -> Self {
        Self {
            server_id: s.server_id,
            name: s.name,
            connected: s.connected,
            tool_count: s.tool_count as u32,
            last_error: s.last_error,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiMcpToolInfo {
    pub server_id: String,
    pub server_name: String,
    pub tool_name: String,
    pub namespaced_name: String,
    pub description: String,
}

impl From<McpToolInfo> for ApiMcpToolInfo {
    fn from(t: McpToolInfo) -> Self {
        Self {
            server_id: t.server_id,
            server_name: t.server_name,
            tool_name: t.tool_name,
            namespaced_name: t.namespaced_name,
            description: t.description,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiImageAttachment {
    pub name: String,
    pub mime: String,
    pub data_base64: String,
}

impl From<ApiImageAttachment> for ImageAttachment {
    fn from(a: ApiImageAttachment) -> Self {
        Self {
            name: a.name,
            mime: a.mime,
            data_base64: a.data_base64,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiMessageImageRef {
    pub seq: i64,
    pub artifact_id: String,
    pub mime: String,
    pub data_base64: String,
}

impl From<MessageImageRef> for ApiMessageImageRef {
    fn from(r: MessageImageRef) -> Self {
        Self {
            seq: r.seq,
            artifact_id: r.artifact_id,
            mime: r.mime,
            data_base64: r.data_base64,
        }
    }
}

pub fn get_load_workspace_rules() -> Result<bool, String> {
    Ok(engine()?.load_workspace_rules())
}

pub fn set_load_workspace_rules(enabled: bool) -> Result<(), String> {
    engine()?
        .set_load_workspace_rules(enabled)
        .map_err(|err| err.to_string())
}

pub fn get_workspace_rules_info(
    workspace_path: Option<String>,
) -> Result<Option<ApiWorkspaceRulesInfo>, String> {
    Ok(engine()?
        .workspace_rules_info(workspace_path.as_deref())
        .map(Into::into))
}

#[derive(Debug, Clone)]
pub struct ApiAgentProfile {
    pub id: String,
    pub name: String,
    pub description: String,
    pub system_prompt: String,
    pub skill_memory: String,
    pub token_count: u32,
    pub default_mode: String,
    pub allowed_mcp_ids: Vec<String>,
    pub face_shape: String,
    pub updated_at: i64,
}

impl From<AgentProfile> for ApiAgentProfile {
    fn from(a: AgentProfile) -> Self {
        let token_count =
            artoo_core::context::count_tokens_raw(&a.system_prompt)
                + artoo_core::context::count_tokens_raw(&a.skill_memory);
        Self {
            id: a.id,
            name: a.name,
            description: a.description,
            system_prompt: a.system_prompt,
            skill_memory: a.skill_memory,
            token_count,
            default_mode: a.default_mode,
            allowed_mcp_ids: a.allowed_mcp_ids,
            face_shape: a.face_shape,
            updated_at: a.updated_at,
        }
    }
}

impl From<ApiAgentProfile> for AgentProfile {
    fn from(a: ApiAgentProfile) -> Self {
        Self {
            id: a.id,
            name: a.name,
            description: a.description,
            system_prompt: a.system_prompt,
            skill_memory: a.skill_memory,
            default_mode: a.default_mode,
            allowed_mcp_ids: a.allowed_mcp_ids,
            face_shape: a.face_shape,
            updated_at: a.updated_at,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiToolSettings {
    pub native_tool_calling: bool,
    pub auto_approve_reads: bool,
    pub auto_approve_safe_shell: bool,
    pub accessible_paths: Vec<String>,
}

impl From<ToolSettings> for ApiToolSettings {
    fn from(s: ToolSettings) -> Self {
        Self {
            native_tool_calling: s.native_tool_calling,
            auto_approve_reads: s.auto_approve_reads,
            auto_approve_safe_shell: s.auto_approve_safe_shell,
            accessible_paths: s.accessible_paths,
        }
    }
}

impl From<ApiToolSettings> for ToolSettings {
    fn from(s: ApiToolSettings) -> Self {
        Self {
            native_tool_calling: s.native_tool_calling,
            auto_approve_reads: s.auto_approve_reads,
            auto_approve_safe_shell: s.auto_approve_safe_shell,
            accessible_paths: s.accessible_paths,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ApiArtooPathsInfo {
    pub data_dir: String,
    pub skills_dir: String,
    pub db_path: String,
    pub skill_files: Vec<String>,
}

impl From<ArtooPathsInfo> for ApiArtooPathsInfo {
    fn from(p: ArtooPathsInfo) -> Self {
        Self {
            data_dir: p.data_dir,
            skills_dir: p.skills_dir,
            db_path: p.db_path,
            skill_files: p.skill_files,
        }
    }
}

pub fn get_tool_settings() -> Result<ApiToolSettings, String> {
    Ok(engine()?.tool_settings().into())
}

pub fn save_tool_settings(settings: ApiToolSettings) -> Result<(), String> {
    engine()?
        .save_tool_settings(settings.into())
        .map_err(|err| err.to_string())
}

pub fn get_artoo_paths_info() -> Result<ApiArtooPathsInfo, String> {
    Ok(engine()?.artoo_paths_info().into())
}

pub fn list_agents() -> Result<Vec<ApiAgentProfile>, String> {
    Ok(engine()?.list_agents().into_iter().map(Into::into).collect())
}

pub fn save_agent(agent: ApiAgentProfile) -> Result<ApiAgentProfile, String> {
    engine()?
        .save_agent(agent.into())
        .map(Into::into)
        .map_err(|err| err.to_string())
}

pub fn delete_agent(agent_id: String) -> Result<(), String> {
    engine()?
        .delete_agent(&agent_id)
        .map_err(|err| err.to_string())
}

pub fn get_session_agent_id(session_id: String) -> Result<Option<String>, String> {
    Ok(engine()?.get_session_agent_id(&session_id))
}

pub fn set_session_agent(session_id: String, agent_id: Option<String>) -> Result<(), String> {
    engine()?
        .set_session_agent(&session_id, agent_id.as_deref())
        .map_err(|err| err.to_string())
}

pub fn list_mcp_servers() -> Result<Vec<ApiMcpServerConfig>, String> {
    Ok(engine()?
        .list_mcp_servers()
        .into_iter()
        .map(Into::into)
        .collect())
}

pub fn save_mcp_server(server: ApiMcpServerConfig) -> Result<(), String> {
    engine()?
        .save_mcp_server(server.into())
        .map_err(|err| err.to_string())
}

pub fn delete_mcp_server(server_id: String) -> Result<(), String> {
    engine()?
        .delete_mcp_server(&server_id)
        .map_err(|err| err.to_string())
}

pub async fn refresh_mcp_server(server_id: String) -> Result<ApiMcpServerStatus, String> {
    engine()?
        .refresh_mcp_server(&server_id)
        .await
        .map(Into::into)
}

pub fn get_mcp_statuses() -> Result<Vec<ApiMcpServerStatus>, String> {
    Ok(engine()?
        .mcp_statuses()
        .into_iter()
        .map(Into::into)
        .collect())
}

pub fn list_mcp_tools() -> Result<Vec<ApiMcpToolInfo>, String> {
    Ok(engine()?
        .list_mcp_tools()
        .into_iter()
        .map(Into::into)
        .collect())
}

pub fn list_session_images(session_id: String) -> Result<Vec<ApiMessageImageRef>, String> {
    engine()?
        .list_session_images(&session_id)
        .map(|list| list.into_iter().map(Into::into).collect())
        .map_err(|err| err.to_string())
}

pub async fn send_message(
    session_id: String,
    user_text: String,
    sink: crate::frb_generated::StreamSink<ApiAgentEvent>,
) -> Result<(), String> {
    let e = engine()?;
    e.send_message(&session_id, &user_text, |ev| {
        let _ = sink.add(ev.into());
    })
    .await
    .map(|_| ())
    .map_err(|err| err.to_string())
}

pub async fn send_message_with_images(
    session_id: String,
    user_text: String,
    images: Vec<ApiImageAttachment>,
    sink: crate::frb_generated::StreamSink<ApiAgentEvent>,
) -> Result<(), String> {
    let e = engine()?;
    let mapped: Vec<ImageAttachment> = images.into_iter().map(Into::into).collect();
    e.send_message_with_images(&session_id, &user_text, &mapped, |ev| {
        let _ = sink.add(ev.into());
    })
    .await
    .map(|_| ())
    .map_err(|err| err.to_string())
}

pub fn cancel_generation() -> bool {
    match ENGINE.get() {
        Some(e) => e.cancel_active(),
        None => false,
    }
}

pub async fn hello_stream(
    sink: crate::frb_generated::StreamSink<ApiAgentEvent>,
) -> Result<(), String> {
    let steps = [
        (RobotHeadState::Thinking, "Rust engine online…"),
        (RobotHeadState::Working, "Context budgeter & compactor ready."),
        (RobotHeadState::Happy, "Hello from Artoo core!"),
    ];
    for (mood, msg) in steps {
        let _ = sink.add(AgentEvent::FaceState(mood).into());
        let _ = sink.add(
            AgentEvent::Status {
                message: msg.to_string(),
            }
            .into(),
        );
        tokio::time::sleep(std::time::Duration::from_millis(220)).await;
    }
    let _ = sink.add(AgentEvent::Done.into());
    Ok(())
}
