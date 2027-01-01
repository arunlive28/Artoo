//! Token counting, API usage calibration, layered system prompt composition,
//! and per-slot context window budgeting.

use std::collections::HashSet;
use std::sync::OnceLock;

use serde::{Deserialize, Serialize};
use tiktoken_rs::{cl100k_base, CoreBPE};

use crate::llm::{ChatMessage, ToolCallPayload};
use crate::storage::{CompactionRecord, MessageRecord};
use crate::AgentMode;

pub const DEFAULT_BASE_SYSTEM_PROMPT: &str =
    "You are Artoo, a concise, helpful AI assistant running inside a local-first desktop app.";

pub const RECALL_INSTRUCTION_LAYER: &str =
    "Long-term transcript memory: Full conversation history is stored outside the context window on disk. Older turns may be replaced by a <conversation_summary> block referencing message #seq numbers. When exact earlier details are needed, search or read the transcript before guessing.";

static BPE: OnceLock<Option<CoreBPE>> = OnceLock::new();

fn bpe() -> Option<&'static CoreBPE> {
    BPE.get_or_init(|| cl100k_base().ok()).as_ref()
}

/// Counts tokens with `tiktoken-rs` (`cl100k_base`) and scales by a rolling
/// calibration multiplier learned from server-reported `usage.prompt_tokens`.
pub fn count_tokens_raw(text: &str) -> u32 {
    if text.is_empty() {
        return 0;
    }
    match bpe() {
        Some(enc) => enc.encode_with_special_tokens(text).len() as u32,
        None => ((text.chars().count() as f64) / 4.0).ceil() as u32,
    }
}

pub fn count_tokens_calibrated(text: &str, calibration: f32) -> u32 {
    let raw = count_tokens_raw(text) as f32;
    let factor = calibration.clamp(0.5, 2.5);
    (raw * factor).ceil() as u32
}

/// Smoothly updates the calibration multiplier using Exponential Moving Average
/// against an API-reported `prompt_tokens` value.
pub fn update_calibration(current: f32, estimated_raw: u32, actual_prompt_tokens: u32) -> f32 {
    if estimated_raw < 20 || actual_prompt_tokens == 0 {
        return current;
    }
    let observed = (actual_prompt_tokens as f32 / estimated_raw as f32).clamp(0.5, 2.5);
    let ema = current * 0.7 + observed * 0.3;
    ema.clamp(0.5, 2.5)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ContextBudgetConfig {
    pub system_share: f32,
    pub tools_share: f32,
    pub memory_share: f32,
    pub summary_share: f32,
    pub tail_share: f32,
    pub safety_margin_share: f32,
    /// AnythingLLM-style automatic compaction trigger (default 0.85 = 85%).
    pub compaction_threshold: f32,
    /// Minimum number of recent verbatim messages left untouched on compaction.
    pub min_verbatim_messages: usize,
}

impl Default for ContextBudgetConfig {
    fn default() -> Self {
        Self {
            system_share: 0.12,
            tools_share: 0.10,
            memory_share: 0.10,
            summary_share: 0.15,
            tail_share: 0.48,
            safety_margin_share: 0.05,
            compaction_threshold: 0.85,
            min_verbatim_messages: 4,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ContextBudgetReport {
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
    pub total_transcript_messages: usize,
    pub sent_verbatim_messages: usize,
    pub compacted_messages: usize,
    pub active_compaction_end_seq: Option<i64>,
}

#[derive(Debug, Clone)]
pub struct AssembledContext {
    pub messages: Vec<ChatMessage>,
    pub report: ContextBudgetReport,
    pub raw_estimated_tokens: u32,
}

pub fn mode_addendum(mode: AgentMode) -> &'static str {
    match mode {
        AgentMode::Chat => {
            "Mode: CHAT. Converse clearly and concisely. Workspace editing tools are disabled."
        }
        AgentMode::Plan => {
            "Mode: ACTION / PLAN. Explore and design carefully without modifying project files. Produce structured, reviewable step-by-step plans."
        }
        AgentMode::Build => {
            "Mode: ACTION / BUILD. Implement changes cleanly, respect permissions, and verify results."
        }
    }
}

/// Composes the layered system prompt + mode addendum + optional pinned memory
/// + transcript recall note + rolling compaction summary.
pub fn compose_system_layers(
    base_prompt: &str,
    mode: AgentMode,
    pinned_memory: &str,
    active_summary: Option<&CompactionRecord>,
) -> (String, String, String, String) {
    let base = if base_prompt.trim().is_empty() {
        DEFAULT_BASE_SYSTEM_PROMPT
    } else {
        base_prompt.trim()
    };
    let system_layer = format!("{base}\n\n{}\n\n{RECALL_INSTRUCTION_LAYER}", mode_addendum(mode));
    let memory_layer = if pinned_memory.trim().is_empty() {
        String::new()
    } else {
        format!("<pinned_memory>\n{}\n</pinned_memory>", pinned_memory.trim())
    };
    let summary_layer = match active_summary {
        Some(c) if !c.summary_text.trim().is_empty() => format!(
            "<conversation_summary range=\"#{}..#{}\" model=\"{}\">\n{}\n</conversation_summary>",
            c.start_seq,
            c.end_seq,
            c.model_used,
            c.summary_text.trim()
        ),
        _ => String::new(),
    };

    let mut combined = system_layer.clone();
    if !memory_layer.is_empty() {
        combined.push_str("\n\n");
        combined.push_str(&memory_layer);
    }
    if !summary_layer.is_empty() {
        combined.push_str("\n\n");
        combined.push_str(&summary_layer);
    }
    (combined, system_layer, memory_layer, summary_layer)
}

#[allow(clippy::too_many_arguments)]
pub fn assemble_context(
    base_prompt: &str,
    mode: AgentMode,
    pinned_memory: &str,
    all_messages: &[MessageRecord],
    active_compaction: Option<&CompactionRecord>,
    tool_schema_json: Option<&str>,
    draft_user_text: Option<&str>,
    context_window_tokens: u32,
    max_output_tokens: u32,
    config: &ContextBudgetConfig,
    calibration: f32,
) -> AssembledContext {
    let safety_margin = ((context_window_tokens as f32) * config.safety_margin_share.clamp(0.0, 0.25))
        .ceil() as u32;
    let usable_input_budget = context_window_tokens
        .saturating_sub(max_output_tokens)
        .saturating_sub(safety_margin)
        .max(256);

    let system_cap = ((usable_input_budget as f32) * config.system_share.clamp(0.05, 0.5)).ceil() as u32;
    let tools_cap = ((usable_input_budget as f32) * config.tools_share.clamp(0.02, 0.4)).ceil() as u32;
    let memory_cap = ((usable_input_budget as f32) * config.memory_share.clamp(0.02, 0.4)).ceil() as u32;
    let summary_cap = ((usable_input_budget as f32) * config.summary_share.clamp(0.05, 0.5)).ceil() as u32;
    let tail_cap = ((usable_input_budget as f32) * config.tail_share.clamp(0.1, 0.85)).ceil() as u32;

    let cutoff_seq = active_compaction.map(|c| c.end_seq).unwrap_or(0);
    let tail_records: Vec<&MessageRecord> =
        all_messages.iter().filter(|m| m.seq > cutoff_seq).collect();
    let pinned_archived: Vec<&MessageRecord> = all_messages
        .iter()
        .filter(|m| m.pinned && m.seq <= cutoff_seq)
        .collect();
    let compacted_messages = all_messages.len().saturating_sub(tail_records.len());

    let mut combined_memory = pinned_memory.trim().to_string();
    if !pinned_archived.is_empty() {
        if !combined_memory.is_empty() {
            combined_memory.push_str("\n\n");
        }
        combined_memory.push_str("Pinned earlier messages:");
        for pm in pinned_archived {
            combined_memory.push_str(&format!("\n[#{} {}] {}", pm.seq, pm.role, pm.content));
        }
    }

    // Enforce hard cap on pinned_memory so a huge note cannot starve the verbatim tail.
    let mut memory_truncated = false;
    let effective_memory = if !combined_memory.trim().is_empty()
        && count_tokens_calibrated(&combined_memory, calibration) > memory_cap
    {
        memory_truncated = true;
        let max_chars = ((memory_cap as f32) * 3.2).floor() as usize;
        let clipped: String = combined_memory.chars().take(max_chars.max(32)).collect();
        format!("{clipped}\n…[truncated to memory budget cap]")
    } else {
        combined_memory
    };

    let (combined_system, system_layer, memory_layer, summary_layer) =
        compose_system_layers(base_prompt, mode, &effective_memory, active_compaction);

    let system_raw = count_tokens_raw(&system_layer) + 4;
    let memory_raw = if memory_layer.is_empty() {
        0
    } else {
        count_tokens_raw(&memory_layer) + 4
    };
    let summary_raw = if summary_layer.is_empty() {
        0
    } else {
        count_tokens_raw(&summary_layer) + 4
    };
    let tools_raw = tool_schema_json.map(count_tokens_raw).unwrap_or(0);

    let mut tail_raw: u32 = 0;
    for m in &tail_records {
        tail_raw += count_tokens_raw(&m.content) + 4;
        if let Some(ref tc) = m.tool_calls_json {
            tail_raw += count_tokens_raw(tc);
        }
    }

    let current_turn_raw = draft_user_text
        .filter(|s| !s.trim().is_empty())
        .map(|s| count_tokens_raw(s) + 4)
        .unwrap_or(0);

    let total_raw = system_raw + tools_raw + memory_raw + summary_raw + tail_raw + current_turn_raw;
    let factor = calibration.clamp(0.5, 2.5);
    let scale = |r: u32| (r as f32 * factor).ceil() as u32;

    let system_tokens = scale(system_raw);
    let tools_tokens = scale(tools_raw);
    let memory_tokens = scale(memory_raw);
    let summary_tokens = scale(summary_raw);
    let tail_tokens = scale(tail_raw);
    let current_turn_tokens = scale(current_turn_raw);
    let total_used_tokens =
        system_tokens + tools_tokens + memory_tokens + summary_tokens + tail_tokens + current_turn_tokens;

    let fill_ratio = (total_used_tokens as f32) / (usable_input_budget as f32);
    let threshold = config.compaction_threshold.clamp(0.3, 0.98);
    let needs_compaction =
        fill_ratio >= threshold && tail_records.len() > config.min_verbatim_messages;

    let mut messages = Vec::with_capacity(tail_records.len() + 2);
    messages.push(ChatMessage {
        role: "system".to_string(),
        content: Some(combined_system),
        tool_calls: None,
        tool_call_id: None,
        image_urls: Vec::new(),
    });
    let mut dropped_tool_call_ids: HashSet<String> = HashSet::new();
    for m in &tail_records {
        if m.role == "tool" {
            if let Some(ref id) = m.tool_call_id {
                if dropped_tool_call_ids.contains(id) {
                    continue;
                }
            }
        }
        let mut content = m.content.clone();
        let tool_calls = m.tool_calls_json.as_deref().and_then(|raw| {
            let parsed: Vec<ToolCallPayload> = serde_json::from_str(raw).ok()?;
            let mut valid = Vec::with_capacity(parsed.len());
            let mut dropped_any = false;
            for tc in parsed {
                let args_ok = tc.function.arguments.trim().is_empty()
                    || serde_json::from_str::<serde_json::Value>(&tc.function.arguments).is_ok();
                if args_ok {
                    valid.push(tc);
                } else {
                    dropped_any = true;
                    if !tc.id.is_empty() {
                        dropped_tool_call_ids.insert(tc.id);
                    }
                }
            }
            if dropped_any && valid.is_empty() && content.trim().is_empty() {
                content = "[Previous tool call had invalid/truncated JSON arguments and was skipped.]"
                    .to_string();
            }
            if valid.is_empty() {
                None
            } else {
                Some(valid)
            }
        });
        messages.push(ChatMessage {
            role: m.role.clone(),
            content: Some(content),
            tool_calls,
            tool_call_id: m.tool_call_id.clone(),
            image_urls: Vec::new(),
        });
    }
    if let Some(draft) = draft_user_text.filter(|s| !s.trim().is_empty()) {
        messages.push(ChatMessage {
            role: "user".to_string(),
            content: Some(draft.to_string()),
            tool_calls: None,
            tool_call_id: None,
            image_urls: Vec::new(),
        });
    }

    AssembledContext {
        messages,
        report: ContextBudgetReport {
            total_context_window: context_window_tokens,
            reserved_output_tokens: max_output_tokens,
            safety_margin_tokens: safety_margin,
            usable_input_budget,
            system_tokens,
            tools_tokens,
            memory_tokens,
            summary_tokens,
            tail_tokens,
            current_turn_tokens,
            system_cap,
            tools_cap,
            memory_cap,
            summary_cap,
            tail_cap,
            memory_truncated,
            total_used_tokens,
            fill_ratio,
            compaction_threshold: threshold,
            needs_compaction,
            calibration_factor: factor,
            total_transcript_messages: all_messages.len(),
            sent_verbatim_messages: tail_records.len(),
            compacted_messages,
            active_compaction_end_seq: active_compaction.map(|c| c.end_seq),
        },
        raw_estimated_tokens: total_raw,
    }
}

/// Discovers workspace instruction files (`AGENTS.md`, `.artoo/rules.md`,
/// `.cursorrules`) in priority order. Caps content to 12 KB to protect context budgets.
pub fn discover_workspace_rules(workspace_root: &std::path::Path) -> Option<(String, String)> {
    const CANDIDATES: &[&str] = &["AGENTS.md", ".artoo/rules.md", ".cursorrules"];
    const MAX_BYTES: usize = 12 * 1024;
    for rel in CANDIDATES {
        let path = workspace_root.join(rel);
        if path.is_file() {
            if let Ok(raw) = std::fs::read_to_string(&path) {
                let trimmed = raw.trim();
                if !trimmed.is_empty() {
                    let clipped = if trimmed.len() > MAX_BYTES {
                        let safe: String = trimmed.chars().take(MAX_BYTES).collect();
                        format!("{safe}\n…[workspace rules truncated to 12 KB]")
                    } else {
                        trimmed.to_string()
                    };
                    return Some(((*rel).to_string(), clipped));
                }
            }
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mk_msg(seq: i64, role: &str, content: &str, tool_calls_json: Option<&str>, tool_call_id: Option<&str>) -> MessageRecord {
        MessageRecord {
            session_id: "s".to_string(),
            seq,
            role: role.to_string(),
            content: content.to_string(),
            reasoning_content: None,
            tool_calls_json: tool_calls_json.map(ToString::to_string),
            tool_call_id: tool_call_id.map(ToString::to_string),
            token_estimate: 0,
            pinned: false,
            created_at: 0,
        }
    }

    #[test]
    fn sanitizes_truncated_tool_call_and_orphan_result() {
        let broken = r#"[{"id":"call_bad","type":"function","function":{"name":"write_file","arguments":"{\"path\":\"a.py\",\"content\":\"x"}}]"#;
        let ok = r#"[{"id":"call_ok","type":"function","function":{"name":"read_file","arguments":"{\"path\":\"a.py\"}"}}]"#;
        let msgs = vec![
            mk_msg(1, "user", "hi", None, None),
            mk_msg(2, "assistant", "", Some(broken), None),
            mk_msg(3, "tool", "DENIED", None, Some("call_bad")),
            mk_msg(4, "assistant", "", Some(ok), None),
            mk_msg(5, "tool", "ok", None, Some("call_ok")),
        ];
        let assembled = assemble_context(
            "sys",
            AgentMode::Build,
            "",
            &msgs,
            None,
            None,
            None,
            32768,
            4096,
            &ContextBudgetConfig::default(),
            1.0,
        );
        // system + user + sanitized assistant + valid assistant + valid tool = 5 (call_bad tool result dropped)
        assert_eq!(assembled.messages.len(), 5);
        assert!(assembled.messages[2].tool_calls.is_none());
        assert!(assembled.messages[2]
            .content
            .as_deref()
            .unwrap_or("")
            .contains("invalid/truncated JSON"));
        assert!(assembled.messages[3].tool_calls.is_some());
        assert_eq!(assembled.messages[4].role, "tool");
        assert_eq!(assembled.messages[4].tool_call_id.as_deref(), Some("call_ok"));
    }
}
