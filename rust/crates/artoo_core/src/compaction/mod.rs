//! AnythingLLM-style automatic & manual (`/compact`) rolling compaction.
//!
//! Splits the active verbatim history into:
//! - Older messages → summarized into an updated rolling summary
//! - Recent verbatim tail → left completely untouched
//!
//! Splitting strictly respects tool-call / tool-result pair boundaries so an
//! OpenAI-compatible API never receives an orphaned `tool` message.

use tokio_util::sync::CancellationToken;

use crate::context::count_tokens_calibrated;
use crate::llm::{ChatMessage, OpenAiClient};
use crate::storage::{CompactionRecord, MessageRecord, ProviderProfile};

const COMPACTION_SYSTEM_PROMPT: &str = r#"You are a precise conversation compactor. Produce an updated, concise, structured rolling summary of the conversation so an AI agent can continue seamlessly without losing critical facts.

Keep strictly factual — never invent details. Output Markdown with these sections:
- **Goals & Intent**: What the user is trying to accomplish.
- **Key Decisions**: Technical, design, or workflow decisions already made.
- **Constraints & Preferences**: Rules, libraries, style, or explicit user preferences.
- **Facts & Entities**: Important names, paths, commands, APIs, errors, and values.
- **Open Tasks**: Remaining work or unresolved questions.
- **Transcript Pointers**: Cite specific `#seq` numbers for major topics so the agent can recall exact verbatim text via transcript search later."#;

#[derive(Debug, Clone)]
pub struct CompactionSplit<'a> {
    pub to_summarize: Vec<&'a MessageRecord>,
    pub verbatim_tail_start_seq: i64,
}

/// Selects the older messages to fold into the rolling summary while leaving
/// at least `min_verbatim_messages` untouched and keeping tool-call/result
/// pairs intact.
pub fn select_compaction_split<'a>(
    active_messages: &'a [MessageRecord],
    min_verbatim_messages: usize,
) -> Option<CompactionSplit<'a>> {
    if active_messages.len() <= min_verbatim_messages {
        return None;
    }

    let mut split_idx = active_messages.len().saturating_sub(min_verbatim_messages);

    // Never orphan a `tool` result message at the start of the verbatim tail:
    // walk split_idx backward until the tail does not begin with role=="tool".
    while split_idx > 0 && active_messages[split_idx].role == "tool" {
        split_idx -= 1;
    }

    if split_idx == 0 {
        return None;
    }

    Some(CompactionSplit {
        to_summarize: active_messages[..split_idx].iter().collect(),
        verbatim_tail_start_seq: active_messages[split_idx].seq,
    })
}

pub fn build_compaction_messages(
    existing_summary: Option<&CompactionRecord>,
    to_summarize: &[&MessageRecord],
) -> Vec<ChatMessage> {
    let mut user_body = String::new();
    if let Some(prev) = existing_summary {
        user_body.push_str("### Existing Summary\n");
        user_body.push_str(prev.summary_text.trim());
        user_body.push_str("\n\n");
    }
    user_body.push_str("### Newly Archived Conversation Turns\n");
    for msg in to_summarize {
        let preview = if msg.content.chars().count() > 2400 {
            let head: String = msg.content.chars().take(1800).collect();
            let tail_len = msg.content.chars().count();
            let tail: String = msg
                .content
                .chars()
                .skip(tail_len.saturating_sub(400))
                .collect();
            format!("{head}\n…[truncated for compaction]…\n{tail}")
        } else {
            msg.content.clone()
        };
        user_body.push_str(&format!("[#{} {}]\n{}\n\n", msg.seq, msg.role, preview));
    }
    user_body.push_str("Produce the merged, updated rolling summary now.");

    vec![
        ChatMessage {
            role: "system".to_string(),
            content: Some(COMPACTION_SYSTEM_PROMPT.to_string()),
            tool_calls: None,
            tool_call_id: None,
            image_urls: Vec::new(),
        },
        ChatMessage {
            role: "user".to_string(),
            content: Some(user_body),
            tool_calls: None,
            tool_call_id: None,
            image_urls: Vec::new(),
        },
    ]
}

/// Deterministic fallback used if the compaction LLM call fails (e.g., offline
/// or rate-limited) so long conversations never deadlock.
pub fn fallback_extractive_summary(
    existing_summary: Option<&CompactionRecord>,
    to_summarize: &[&MessageRecord],
) -> String {
    let mut out = String::new();
    if let Some(prev) = existing_summary {
        out.push_str(prev.summary_text.trim());
        out.push_str("\n\n");
    }
    out.push_str("- **Archived Turns (extractive fallback)**:\n");
    for msg in to_summarize {
        let one_line = msg
            .content
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ");
        let snippet: String = one_line.chars().take(140).collect();
        let ellipsis = if one_line.chars().count() > 140 {
            "…"
        } else {
            ""
        };
        out.push_str(&format!("  - `#{}` {}: {}{}\n", msg.seq, msg.role, snippet, ellipsis));
    }
    out.trim().to_string()
}

pub struct CompactionOutput {
    pub start_seq: i64,
    pub end_seq: i64,
    pub summary_text: String,
    pub tokens_before: i64,
    pub tokens_after: i64,
    pub model_used: String,
    pub used_fallback: bool,
}

/// Calls the compaction model (or `profile.compaction_model` override) to build
/// the rolling summary, gracefully falling back to an extractive summary on error.
pub async fn generate_compaction(
    llm: &OpenAiClient,
    profile: &ProviderProfile,
    existing_summary: Option<&CompactionRecord>,
    to_summarize: &[&MessageRecord],
    calibration: f32,
    cancel: CancellationToken,
) -> CompactionOutput {
    let start_seq = existing_summary
        .map(|c| c.start_seq)
        .unwrap_or_else(|| to_summarize.first().map(|m| m.seq).unwrap_or(1));
    let end_seq = to_summarize.last().map(|m| m.seq).unwrap_or(start_seq);

    let mut raw_before_text = existing_summary
        .map(|c| c.summary_text.clone())
        .unwrap_or_default();
    for m in to_summarize {
        raw_before_text.push('\n');
        raw_before_text.push_str(&m.content);
    }
    let tokens_before = count_tokens_calibrated(&raw_before_text, calibration) as i64;

    let mut summary_profile = profile.clone();
    if let Some(ref override_model) = profile.compaction_model {
        if !override_model.trim().is_empty() {
            summary_profile.model = override_model.trim().to_string();
        }
    }
    summary_profile.temperature = 0.2;
    summary_profile.max_output_tokens = summary_profile.max_output_tokens.min(1024).max(256);

    let prompt = build_compaction_messages(existing_summary, to_summarize);
    let llm_res = llm
        .stream_chat(&summary_profile, &prompt, None, cancel, |_| {})
        .await;

    let (summary_text, model_used, used_fallback) = match llm_res {
        Ok(resp) if !resp.content.trim().is_empty() => {
            (resp.content.trim().to_string(), summary_profile.model, false)
        }
        _ => (
            fallback_extractive_summary(existing_summary, to_summarize),
            "extractive-fallback".to_string(),
            true,
        ),
    };

    let tokens_after = count_tokens_calibrated(&summary_text, calibration) as i64;

    CompactionOutput {
        start_seq,
        end_seq,
        summary_text,
        tokens_before,
        tokens_after,
        model_used,
        used_fallback,
    }
}
