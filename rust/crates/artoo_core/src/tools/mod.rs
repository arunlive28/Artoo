//! Built-in tool registry, OpenAI function schemas, OpenCode-style permission
//! gate (`allow` / `ask` / `deny`), workspace containment, diff previewing,
//! and oversized tool-output spooling to SQLite `artifacts`.

use std::collections::HashSet;
use std::path::{Component, Path, PathBuf};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::process::Command;
use tokio_util::sync::CancellationToken;

use crate::storage::TranscriptStore;
use crate::{AgentMode, RobotHeadState};

pub const MAX_TOOL_OUTPUT_BYTES: usize = 8192;
pub const COMMAND_TIMEOUT_SECS: u64 = 30;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PermissionDecision {
    Allow,
    Ask,
    Deny,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ApprovalChoice {
    AllowOnce,
    AllowSession,
    Deny,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PermissionRule {
    pub tool: String,
    pub pattern: String,
    pub decision: PermissionDecision,
}

pub fn matches_glob(pattern: &str, text: &str) -> bool {
    let pat = pattern.trim();
    if pat.is_empty() || pat == "*" || pat == "**" {
        return true;
    }
    let normalized_pat = pat.replace("**", "*");
    let parts: Vec<&str> = normalized_pat.split('*').collect();
    if parts.len() == 1 {
        return text == pat;
    }
    let mut rest = text;
    for (idx, part) in parts.iter().enumerate() {
        if part.is_empty() {
            continue;
        }
        if idx == 0 {
            if !rest.starts_with(part) {
                return false;
            }
            rest = &rest[part.len()..];
        } else if idx == parts.len() - 1 {
            if !rest.ends_with(part) {
                return false;
            }
            rest = "";
        } else if let Some(pos) = rest.find(part) {
            rest = &rest[pos + part.len()..];
        } else {
            return false;
        }
    }
    true
}

/// Evaluates user-defined persistent permission rules (OpenCode-style) before
/// falling back to the built-in mode policy. Destructive commands always stay denied.
pub fn evaluate_permission_with_rules(
    mode: AgentMode,
    tool_name: &str,
    args: &Value,
    session_allows: &HashSet<String>,
    rules: &[PermissionRule],
) -> (PermissionDecision, String) {
    if tool_name == "run_command" {
        let cmd = args.get("command").and_then(Value::as_str).unwrap_or("");
        if is_destructive_command(cmd) {
            return (
                PermissionDecision::Deny,
                "Blocked destructive shell command by safety guardrail.".to_string(),
            );
        }
    }

    let subject = match tool_name {
        "run_command" => args.get("command").and_then(Value::as_str).unwrap_or(""),
        "write_file" | "edit_file" | "read_file" | "list_files" => {
            args.get("path").and_then(Value::as_str).unwrap_or("")
        }
        _ => "",
    };

    // Only apply custom rules when the mode itself permits the tool category.
    let mode_allows_category = !matches!(
        (mode, tool_name),
        (AgentMode::Chat, "write_file" | "edit_file" | "run_command" | "list_files" | "read_file" | "grep_search")
            | (AgentMode::Plan, "edit_file" | "run_command")
    );
    if mode_allows_category {
        let mut matched: Option<&PermissionRule> = None;
        for rule in rules {
            if matches_glob(&rule.tool, tool_name) && matches_glob(&rule.pattern, subject) {
                matched = Some(rule);
            }
        }
        if let Some(rule) = matched {
            return (
                rule.decision,
                format!("Matched rule: {} {}", rule.tool, rule.pattern),
            );
        }
    }

    evaluate_permission(mode, tool_name, args, session_allows)
}

/// Fallback parser for small local models that emit tool calls inside fenced
/// ```` ```tool_call ```` or ```` ```json ```` blocks instead of OpenAI `tool_calls`.
pub fn parse_json_tool_calls(text: &str) -> Vec<crate::llm::ToolCallPayload> {
    let mut calls = Vec::new();
    let mut rest = text;
    let mut counter = 0usize;
    while let Some(start) = rest.find("```") {
        let after_fence = &rest[start + 3..];
        let Some(nl) = after_fence.find('\n') else {
            break;
        };
        let lang = after_fence[..nl].trim().to_lowercase();
        let body_start = &after_fence[nl + 1..];
        let Some(end) = body_start.find("```") else {
            break;
        };
        let body = body_start[..end].trim();
        rest = &body_start[end + 3..];

        if lang != "tool_call" && lang != "json" {
            continue;
        }
        let Ok(val) = serde_json::from_str::<Value>(body) else {
            continue;
        };
        let Some(name) = val.get("name").and_then(Value::as_str) else {
            continue;
        };
        let Some(args_val) = val.get("arguments").or_else(|| val.get("args")) else {
            continue;
        };
        let args_str = if args_val.is_string() {
            args_val.as_str().unwrap_or("{}").to_string()
        } else {
            serde_json::to_string(args_val).unwrap_or_else(|_| "{}".to_string())
        };
        counter += 1;
        calls.push(crate::llm::ToolCallPayload {
            id: format!("fallback_call_{counter}"),
            call_type: "function".to_string(),
            function: crate::llm::FunctionCallPayload {
                name: name.to_string(),
                arguments: args_str,
            },
        });
    }
    calls
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ToolExecutionOutput {
    pub tool_name: String,
    pub ok: bool,
    pub output: String,
    pub artifact_id: Option<String>,
    pub diff_preview: Option<String>,
}

/// Returns the OpenAI function-calling `tools` JSON schemas allowed for `mode`.
/// Chat mode intentionally omits workspace/shell tools to keep prompt budgets lean.
pub fn schemas_for_mode(mode: AgentMode) -> Vec<Value> {
    let mut tools = vec![
        fn_schema(
            "search_transcript",
            "Search the complete on-disk conversation transcript (including older compacted/summarized turns) using full-text BM25 ranking.",
            json!({
                "type": "object",
                "properties": {
                    "query": { "type": "string", "description": "Keywords to search for." },
                    "limit": { "type": "integer", "description": "Max hits to return (default 10)." }
                },
                "required": ["query"]
            }),
        ),
        fn_schema(
            "read_transcript_range",
            "Read exact verbatim messages from the full on-disk transcript by #seq range.",
            json!({
                "type": "object",
                "properties": {
                    "start_seq": { "type": "integer" },
                    "end_seq": { "type": "integer" }
                },
                "required": ["start_seq", "end_seq"]
            }),
        ),
        fn_schema(
            "get_tool_output",
            "Read a slice of a large truncated tool output previously saved as an artifact_id.",
            json!({
                "type": "object",
                "properties": {
                    "artifact_id": { "type": "string" },
                    "offset": { "type": "integer", "description": "Character offset (default 0)." },
                    "limit": { "type": "integer", "description": "Characters to return (default 4000)." }
                },
                "required": ["artifact_id"]
            }),
        ),
        fn_schema(
            "list_compactions",
            "List prior compaction summary boundaries (#start_seq..#end_seq) for the current session.",
            json!({ "type": "object", "properties": {} }),
        ),
    ];

    if matches!(mode, AgentMode::Plan | AgentMode::Build) {
        tools.extend([
            fn_schema(
                "list_files",
                "List files and directories inside the active workspace.",
                json!({
                    "type": "object",
                    "properties": {
                        "path": { "type": "string", "description": "Relative path inside workspace (default '.')." },
                        "max_depth": { "type": "integer", "description": "Max traversal depth (default 3)." }
                    }
                }),
            ),
            fn_schema(
                "read_file",
                "Read a UTF-8 text file inside the active workspace with line numbers.",
                json!({
                    "type": "object",
                    "properties": {
                        "path": { "type": "string" },
                        "start_line": { "type": "integer", "description": "1-indexed start line." },
                        "end_line": { "type": "integer", "description": "1-indexed inclusive end line." }
                    },
                    "required": ["path"]
                }),
            ),
            fn_schema(
                "grep_search",
                "Case-insensitive substring search across text files inside the active workspace.",
                json!({
                    "type": "object",
                    "properties": {
                        "pattern": { "type": "string" },
                        "path": { "type": "string", "description": "Optional relative subdirectory." }
                    },
                    "required": ["pattern"]
                }),
            ),
            fn_schema(
                "delegate_task",
                "Spawn an isolated read-only sub-agent to research files or transcript history and return a concise summary.",
                json!({
                    "type": "object",
                    "properties": {
                        "task": { "type": "string", "description": "Focused read-only research or analysis question." },
                        "context": { "type": "string", "description": "Optional brief hint or path to start from." }
                    },
                    "required": ["task"]
                }),
            ),
        ]);
    }

    if matches!(mode, AgentMode::Plan) {
        tools.push(fn_schema(
            "write_file",
            "Write a markdown plan file under `.artoo/plans/` only (repo source files are read-only in Plan mode).",
            json!({
                "type": "object",
                "properties": {
                    "path": { "type": "string" },
                    "content": { "type": "string" }
                },
                "required": ["path", "content"]
            }),
        ));
    }

    if matches!(mode, AgentMode::Build) {
        tools.extend([
            fn_schema(
                "write_file",
                "Create or overwrite a text file inside the active workspace (requires permission).",
                json!({
                    "type": "object",
                    "properties": {
                        "path": { "type": "string" },
                        "content": { "type": "string" }
                    },
                    "required": ["path", "content"]
                }),
            ),
            fn_schema(
                "edit_file",
                "Replace an exact target snippet with replacement text in a workspace file (requires permission).",
                json!({
                    "type": "object",
                    "properties": {
                        "path": { "type": "string" },
                        "target": { "type": "string" },
                        "replacement": { "type": "string" }
                    },
                    "required": ["path", "target", "replacement"]
                }),
            ),
            fn_schema(
                "run_command",
                "Execute a shell command in the active workspace directory (requires permission).",
                json!({
                    "type": "object",
                    "properties": {
                        "command": { "type": "string" }
                    },
                    "required": ["command"]
                }),
            ),
        ]);
    }

    tools
}

fn fn_schema(name: &str, description: &str, parameters: Value) -> Value {
    json!({
        "type": "function",
        "function": {
            "name": name,
            "description": description,
            "parameters": parameters
        }
    })
}

pub fn mood_for_tool(tool_name: &str) -> RobotHeadState {
    match tool_name {
        "search_transcript" | "read_transcript_range" | "grep_search" | "list_files" => {
            RobotHeadState::Searching
        }
        "delegate_task" => RobotHeadState::Thinking,
        _ => RobotHeadState::Working,
    }
}

/// Evaluates OpenCode-style permission (`Allow`, `Ask`, `Deny`) for a tool call.
pub fn evaluate_permission(
    mode: AgentMode,
    tool_name: &str,
    args: &Value,
    session_allows: &HashSet<String>,
) -> (PermissionDecision, String) {
    if tool_name.starts_with("mcp__") {
        if matches!(mode, AgentMode::Chat) {
            return (
                PermissionDecision::Deny,
                "MCP tools are disabled in Chat mode.".to_string(),
            );
        }
        if session_allows.contains(tool_name) {
            return (PermissionDecision::Allow, "Session allowed".to_string());
        }
        return (
            PermissionDecision::Ask,
            format!("Call external MCP tool: {tool_name}"),
        );
    }
    match tool_name {
        "search_transcript" | "read_transcript_range" | "get_tool_output" | "list_compactions" => {
            (PermissionDecision::Allow, "Transcript recall".to_string())
        }
        "delegate_task" => {
            if matches!(mode, AgentMode::Chat) {
                return (
                    PermissionDecision::Deny,
                    "Sub-agents are disabled in Chat mode.".to_string(),
                );
            }
            (
                PermissionDecision::Allow,
                "Read-only isolated sub-agent".to_string(),
            )
        }
        "list_files" | "read_file" | "grep_search" => {
            if matches!(mode, AgentMode::Chat) {
                return (
                    PermissionDecision::Deny,
                    "Workspace tools are disabled in Chat mode.".to_string(),
                );
            }
            (PermissionDecision::Allow, "Read-only workspace access".to_string())
        }
        "write_file" => {
            let rel = args.get("path").and_then(Value::as_str).unwrap_or("");
            match mode {
                AgentMode::Chat => (
                    PermissionDecision::Deny,
                    "write_file is disabled in Chat mode.".to_string(),
                ),
                AgentMode::Plan => {
                    let normalized = rel.replace('\\', "/");
                    if normalized.starts_with(".artoo/plans/") && normalized.ends_with(".md") {
                        if session_allows.contains("write_file") {
                            (PermissionDecision::Allow, "Session allowed".to_string())
                        } else {
                            (
                                PermissionDecision::Ask,
                                format!("Write plan file: {normalized}"),
                            )
                        }
                    } else {
                        (
                            PermissionDecision::Deny,
                            "Plan mode is read-only for repo files (only `.artoo/plans/*.md` allowed)."
                                .to_string(),
                        )
                    }
                }
                AgentMode::Build => {
                    if session_allows.contains("write_file") {
                        (PermissionDecision::Allow, "Session allowed".to_string())
                    } else {
                        (PermissionDecision::Ask, format!("Write file: {rel}"))
                    }
                }
            }
        }
        "edit_file" => {
            let rel = args.get("path").and_then(Value::as_str).unwrap_or("");
            if !matches!(mode, AgentMode::Build) {
                return (
                    PermissionDecision::Deny,
                    "edit_file is only allowed in Action: Build mode.".to_string(),
                );
            }
            if session_allows.contains("edit_file") {
                (PermissionDecision::Allow, "Session allowed".to_string())
            } else {
                (PermissionDecision::Ask, format!("Edit file: {rel}"))
            }
        }
        "run_command" => {
            let cmd = args.get("command").and_then(Value::as_str).unwrap_or("");
            if is_destructive_command(cmd) {
                return (
                    PermissionDecision::Deny,
                    "Blocked destructive shell command by safety guardrail.".to_string(),
                );
            }
            if !matches!(mode, AgentMode::Build) {
                return (
                    PermissionDecision::Deny,
                    "run_command is only allowed in Action: Build mode.".to_string(),
                );
            }
            if session_allows.contains("run_command") {
                (PermissionDecision::Allow, "Session allowed".to_string())
            } else {
                (PermissionDecision::Ask, format!("Run command: {cmd}"))
            }
        }
        _ => (
            PermissionDecision::Deny,
            format!("Unknown tool: {tool_name}"),
        ),
    }
}

fn is_destructive_command(cmd: &str) -> bool {
    let lower = cmd.to_lowercase();
    let patterns = [
        "rm -rf /",
        "rm -rf ~",
        "rm -rf *",
        "sudo ",
        "mkfs",
        "dd if=",
        ":(){",
        "shutdown",
        "reboot",
    ];
    patterns.iter().any(|p| lower.contains(p))
}

/// Builds a concise diff preview for `edit_file` / `write_file` approval cards.
pub fn build_approval_diff(
    tool_name: &str,
    args: &Value,
    workspace_root: Option<&Path>,
) -> Option<String> {
    let rel = args.get("path").and_then(Value::as_str)?;
    match tool_name {
        "edit_file" => {
            let target = args.get("target").and_then(Value::as_str)?;
            let replacement = args.get("replacement").and_then(Value::as_str)?;
            if let Some(root) = workspace_root {
                if let Ok(path) = resolve_safe_path(root, rel) {
                    if let Ok(old_full) = std::fs::read_to_string(&path) {
                        if old_full.contains(target) {
                            let new_full = old_full.replace(target, replacement);
                            return Some(context_diff(rel, &old_full, &new_full, 2));
                        }
                    }
                }
            }
            Some(simple_diff(rel, target, replacement))
        }
        "write_file" => {
            let content = args.get("content").and_then(Value::as_str)?;
            let old = workspace_root
                .and_then(|root| resolve_safe_path(root, rel).ok())
                .and_then(|p| std::fs::read_to_string(p).ok())
                .unwrap_or_default();
            Some(context_diff(rel, &old, content, 2))
        }
        _ => None,
    }
}

/// Produces a compact unified-style diff showing `context_lines` of unchanged
/// lines around the first changed region.
pub fn context_diff(label: &str, old_text: &str, new_text: &str, context_lines: usize) -> String {
    let old_lines: Vec<&str> = old_text.lines().collect();
    let new_lines: Vec<&str> = new_text.lines().collect();
    let mut prefix = 0usize;
    while prefix < old_lines.len()
        && prefix < new_lines.len()
        && old_lines[prefix] == new_lines[prefix]
    {
        prefix += 1;
    }
    let mut suffix = 0usize;
    while suffix < old_lines.len().saturating_sub(prefix)
        && suffix < new_lines.len().saturating_sub(prefix)
        && old_lines[old_lines.len() - 1 - suffix] == new_lines[new_lines.len() - 1 - suffix]
    {
        suffix += 1;
    }
    let old_end = old_lines.len().saturating_sub(suffix);
    let new_end = new_lines.len().saturating_sub(suffix);
    let ctx_start = prefix.saturating_sub(context_lines);
    let ctx_end = (old_end + context_lines).min(old_lines.len());

    let mut out = format!("--- {label}\n+++ {label}\n");
    for line in &old_lines[ctx_start..prefix] {
        out.push_str(&format!("  {line}\n"));
    }
    for line in old_lines[prefix..old_end].iter().take(24) {
        out.push_str(&format!("- {line}\n"));
    }
    if old_end.saturating_sub(prefix) > 24 {
        out.push_str("- …(truncated)…\n");
    }
    for line in new_lines[prefix..new_end].iter().take(24) {
        out.push_str(&format!("+ {line}\n"));
    }
    if new_end.saturating_sub(prefix) > 24 {
        out.push_str("+ …(truncated)…\n");
    }
    for line in &old_lines[old_end..ctx_end] {
        out.push_str(&format!("  {line}\n"));
    }
    out.trim_end().to_string()
}

pub fn simple_diff(label: &str, old_text: &str, new_text: &str) -> String {
    let mut out = format!("--- {label}\n+++ {label}\n");
    for line in old_text.lines().take(24) {
        out.push_str(&format!("- {line}\n"));
    }
    if old_text.lines().count() > 24 {
        out.push_str("- …(truncated)…\n");
    }
    for line in new_text.lines().take(24) {
        out.push_str(&format!("+ {line}\n"));
    }
    if new_text.lines().count() > 24 {
        out.push_str("+ …(truncated)…\n");
    }
    out.trim_end().to_string()
}

/// Resolves `rel_path` strictly inside `workspace_root`, rejecting `..` escapes
/// and absolute paths outside the workspace.
pub fn resolve_safe_path(workspace_root: &Path, rel_path: &str) -> Result<PathBuf, String> {
    let root = std::fs::canonicalize(workspace_root)
        .map_err(|e| format!("Invalid workspace root '{}': {e}", workspace_root.display()))?;
    let input = Path::new(rel_path);
    if input.is_absolute() {
        let canon = std::fs::canonicalize(input).unwrap_or_else(|_| input.to_path_buf());
        if !canon.starts_with(&root) {
            return Err(format!("Path escapes workspace: {rel_path}"));
        }
        return Ok(canon);
    }

    let mut candidate = root.clone();
    for comp in input.components() {
        match comp {
            Component::CurDir => {}
            Component::Normal(part) => candidate.push(part),
            Component::ParentDir => {
                if !candidate.pop() || !candidate.starts_with(&root) {
                    return Err(format!("Path escapes workspace: {rel_path}"));
                }
            }
            _ => return Err(format!("Unsupported path component in '{rel_path}'")),
        }
    }
    if !candidate.starts_with(&root) {
        return Err(format!("Path escapes workspace: {rel_path}"));
    }
    Ok(candidate)
}

/// Resolves `path_str` inside `workspace_root` (if set) OR inside any configured
/// `extra_roots` (such as `<data_dir>/skills`, `<data_dir>`, or user-approved folders).
/// Returns `(resolved_path, owning_root)`.
pub fn resolve_path_with_roots(
    workspace_root: Option<&Path>,
    extra_roots: &[PathBuf],
    path_str: &str,
) -> Result<(PathBuf, PathBuf), String> {
    let input = Path::new(path_str);
    if input.is_absolute() {
        let canon = std::fs::canonicalize(input).unwrap_or_else(|_| input.to_path_buf());
        if let Some(ws) = workspace_root {
            if let Ok(canon_ws) = std::fs::canonicalize(ws) {
                if canon.starts_with(&canon_ws) {
                    return Ok((canon, canon_ws));
                }
            }
        }
        for root in extra_roots {
            if let Ok(canon_r) = std::fs::canonicalize(root) {
                if canon.starts_with(&canon_r) {
                    return Ok((canon, canon_r));
                }
            }
        }
        return Err(format!(
            "Path '{path_str}' is outside the active workspace and configured accessible folders."
        ));
    }

    if let Some(ws) = workspace_root {
        let canon_ws = std::fs::canonicalize(ws)
            .map_err(|e| format!("Invalid workspace root '{}': {e}", ws.display()))?;
        let resolved = resolve_safe_path(ws, path_str)?;
        return Ok((resolved, canon_ws));
    }

    // No workspace selected: allow resolving relative to an extra root if it exists there.
    for root in extra_roots {
        if let Ok(canon_r) = std::fs::canonicalize(root) {
            if let Ok(resolved) = resolve_safe_path(root, path_str) {
                if resolved.exists() {
                    return Ok((resolved, canon_r));
                }
            }
        }
    }

    Err("No workspace directory selected. Pass an absolute path inside an accessible folder (e.g. the skills folder) or select a workspace.".to_string())
}

/// Executes a validated tool call and spools oversized outputs (> 8 KB) into
/// the SQLite `artifacts` table.
pub async fn execute_tool(
    store: &TranscriptStore,
    session_id: &str,
    workspace_root: Option<&Path>,
    tool_name: &str,
    args: &Value,
    cancel: CancellationToken,
) -> ToolExecutionOutput {
    execute_tool_with_roots(
        store,
        session_id,
        workspace_root,
        &[],
        tool_name,
        args,
        cancel,
    )
    .await
}

/// Like [`execute_tool`], also permitting read-only inspection (`list_files`,
/// `read_file`, `grep_search`) inside user-configured `extra_roots` (including
/// Artoo's `skills/` directory) even when no workspace is selected.
pub async fn execute_tool_with_roots(
    store: &TranscriptStore,
    session_id: &str,
    workspace_root: Option<&Path>,
    extra_roots: &[PathBuf],
    tool_name: &str,
    args: &Value,
    cancel: CancellationToken,
) -> ToolExecutionOutput {
    let raw_result: Result<(String, Option<String>), String> = match tool_name {
        "search_transcript" => exec_search_transcript(store, session_id, args).map(|s| (s, None)),
        "read_transcript_range" => {
            exec_read_transcript_range(store, session_id, args).map(|s| (s, None))
        }
        "get_tool_output" => exec_get_tool_output(store, args).map(|s| (s, None)),
        "list_compactions" => exec_list_compactions(store, session_id).map(|s| (s, None)),
        "list_files" => {
            let rel = args.get("path").and_then(Value::as_str).unwrap_or(".");
            if workspace_root.is_none() && (rel == "." || rel.is_empty()) {
                if extra_roots.is_empty() {
                    Err("No workspace directory selected for this session.".to_string())
                } else {
                    let mut out = String::from("Accessible folders (no workspace selected):\n");
                    for r in extra_roots {
                        out.push_str(&format!("- {}\n", r.display()));
                    }
                    Ok((out.trim_end().to_string(), None))
                }
            } else {
                resolve_path_with_roots(workspace_root, extra_roots, rel).and_then(|(dir, root)| {
                    let max_depth = args
                        .get("max_depth")
                        .and_then(Value::as_u64)
                        .unwrap_or(3)
                        .min(6) as usize;
                    let mut entries = Vec::new();
                    walk_dir(&root, &dir, 0, max_depth, &mut entries);
                    entries.sort();
                    if entries.is_empty() {
                        Ok(("(empty directory)".to_string(), None))
                    } else {
                        Ok((entries.join("\n"), None))
                    }
                })
            }
        }
        "read_file" => {
            let rel = args
                .get("path")
                .and_then(Value::as_str)
                .unwrap_or("");
            if rel.is_empty() {
                Err("Missing required parameter: path".to_string())
            } else {
                resolve_path_with_roots(workspace_root, extra_roots, rel).and_then(|(path, _)| {
                    exec_read_resolved_file(&path, rel, args).map(|s| (s, None))
                })
            }
        }
        "grep_search" => match workspace_root.or_else(|| extra_roots.first().map(PathBuf::as_path)) {
            Some(root) => exec_grep_search(root, args).map(|s| (s, None)),
            None => Err("No workspace directory selected for this session.".to_string()),
        },
        "write_file" => match workspace_root {
            Some(root) => exec_write_file(root, args),
            None => Err("No workspace directory selected for this session.".to_string()),
        },
        "edit_file" => match workspace_root {
            Some(root) => exec_edit_file(root, args),
            None => Err("No workspace directory selected for this session.".to_string()),
        },
        "run_command" => match workspace_root {
            Some(root) => exec_run_command(root, args, cancel).await.map(|s| (s, None)),
            None => Err("No workspace directory selected for this session.".to_string()),
        },
        other => Err(format!("Unknown tool: {other}")),
    };

    match raw_result {
        Ok((text, diff_preview)) => {
            let (output, artifact_id) =
                spool_if_large(store, session_id, tool_name, &text);
            ToolExecutionOutput {
                tool_name: tool_name.to_string(),
                ok: true,
                output,
                artifact_id,
                diff_preview,
            }
        }
        Err(err) => ToolExecutionOutput {
            tool_name: tool_name.to_string(),
            ok: false,
            output: format!("ERROR: {err}"),
            artifact_id: None,
            diff_preview: None,
        },
    }
}

fn spool_if_large(
    store: &TranscriptStore,
    session_id: &str,
    tool_name: &str,
    text: &str,
) -> (String, Option<String>) {
    if text.len() <= MAX_TOOL_OUTPUT_BYTES || tool_name == "get_tool_output" {
        return (text.to_string(), None);
    }
    let artifact_id = store
        .insert_artifact(session_id, None, "tool_output", "text/plain", text)
        .ok();
    let total_chars = text.chars().count();
    let head: String = text.chars().take(3200).collect();
    let tail: String = text
        .chars()
        .skip(total_chars.saturating_sub(1200))
        .collect();
    let note = match &artifact_id {
        Some(id) => format!(
            "\n\n[Output truncated: {total_chars} chars total. Full output saved as artifact_id=\"{id}\". Call get_tool_output to inspect more.]\n\n"
        ),
        None => format!("\n\n[Output truncated: {total_chars} chars total.]\n\n"),
    };
    (format!("{head}{note}{tail}"), artifact_id)
}

fn exec_search_transcript(
    store: &TranscriptStore,
    session_id: &str,
    args: &Value,
) -> Result<String, String> {
    let query = args
        .get("query")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: query")?;
    let limit = args.get("limit").and_then(Value::as_u64).unwrap_or(10) as usize;
    let hits = store
        .search_transcript(query, Some(session_id), limit)
        .map_err(|e| e.to_string())?;
    if hits.is_empty() {
        return Ok(format!("No transcript matches for '{query}'."));
    }
    let mut out = format!("Found {} match(es) for '{query}':\n", hits.len());
    for h in hits {
        out.push_str(&format!(
            "- #{} [{} | {}]: {}\n",
            h.seq, h.role, h.match_source, h.snippet
        ));
    }
    Ok(out.trim_end().to_string())
}

fn exec_read_transcript_range(
    store: &TranscriptStore,
    session_id: &str,
    args: &Value,
) -> Result<String, String> {
    let start_seq = args
        .get("start_seq")
        .and_then(Value::as_i64)
        .ok_or("Missing required parameter: start_seq")?;
    let end_seq = args
        .get("end_seq")
        .and_then(Value::as_i64)
        .ok_or("Missing required parameter: end_seq")?;
    let msgs = store
        .read_transcript_range(session_id, start_seq, end_seq)
        .map_err(|e| e.to_string())?;
    if msgs.is_empty() {
        return Ok(format!("No messages found in range #{start_seq}..#{end_seq}."));
    }
    let mut out = String::new();
    for m in msgs {
        out.push_str(&format!("[#{} {}]\n{}\n\n", m.seq, m.role, m.content));
    }
    Ok(out.trim_end().to_string())
}

fn exec_get_tool_output(store: &TranscriptStore, args: &Value) -> Result<String, String> {
    let id = args
        .get("artifact_id")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: artifact_id")?;
    let offset = args.get("offset").and_then(Value::as_u64).unwrap_or(0) as usize;
    let limit = args
        .get("limit")
        .and_then(Value::as_u64)
        .unwrap_or(4000)
        .min(16000) as usize;
    let content = store
        .get_artifact(id)
        .map_err(|e| e.to_string())?
        .ok_or_else(|| format!("Artifact not found: {id}"))?;
    let total = content.chars().count();
    let slice: String = content.chars().skip(offset).take(limit).collect();
    Ok(format!(
        "[artifact {id} chars {offset}..{} of {total}]\n{slice}",
        (offset + slice.chars().count()).min(total)
    ))
}

fn exec_list_compactions(store: &TranscriptStore, session_id: &str) -> Result<String, String> {
    let comps = store
        .list_compactions(session_id)
        .map_err(|e| e.to_string())?;
    if comps.is_empty() {
        return Ok("No compactions yet in this session.".to_string());
    }
    let mut out = String::new();
    for c in comps {
        out.push_str(&format!(
            "- #{start}..#{end} ({before} -> {after} tok, model={model})\n",
            start = c.start_seq,
            end = c.end_seq,
            before = c.tokens_before,
            after = c.tokens_after,
            model = c.model_used
        ));
    }
    Ok(out.trim_end().to_string())
}

fn walk_dir(root: &Path, dir: &Path, depth: usize, max_depth: usize, out: &mut Vec<String>) {
    if depth > max_depth || out.len() >= 400 {
        return;
    }
    let Ok(rd) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in rd.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if matches!(name.as_str(), ".git" | "target" | "node_modules" | "build" | ".dart_tool") {
            continue;
        }
        let path = entry.path();
        let rel = path
            .strip_prefix(root)
            .unwrap_or(&path)
            .display()
            .to_string();
        if path.is_dir() {
            out.push(format!("{rel}/"));
            walk_dir(root, &path, depth + 1, max_depth, out);
        } else {
            out.push(rel);
        }
        if out.len() >= 400 {
            out.push("…(entry limit reached)…".to_string());
            break;
        }
    }
}

fn exec_read_resolved_file(path: &Path, label: &str, args: &Value) -> Result<String, String> {
    let start_line = args
        .get("start_line")
        .and_then(Value::as_u64)
        .unwrap_or(1)
        .max(1) as usize;
    let end_line = args
        .get("end_line")
        .and_then(Value::as_u64)
        .unwrap_or(start_line as u64 + 299) as usize;

    let text = std::fs::read_to_string(path).map_err(|e| format!("Failed reading {label}: {e}"))?;
    let lines: Vec<&str> = text.lines().collect();
    let total = lines.len();
    let from = (start_line - 1).min(total);
    let to = end_line.min(total);
    let mut out = format!("[{label}: lines {start_line}..{to} of {total}]\n");
    for (idx, line) in lines[from..to].iter().enumerate() {
        out.push_str(&format!("{:>4} | {line}\n", from + idx + 1));
    }
    Ok(out.trim_end().to_string())
}

fn exec_grep_search(root: &Path, args: &Value) -> Result<String, String> {
    let pattern = args
        .get("pattern")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: pattern")?;
    let rel = args.get("path").and_then(Value::as_str).unwrap_or(".");
    let dir = resolve_safe_path(root, rel)?;
    let canon_root = std::fs::canonicalize(root).map_err(|e| e.to_string())?;
    let needle = pattern.to_lowercase();
    let mut files = Vec::new();
    walk_dir(&canon_root, &dir, 0, 5, &mut files);

    let mut hits = Vec::new();
    for rel_file in files {
        if rel_file.ends_with('/') || rel_file.starts_with('…') {
            continue;
        }
        let full = canon_root.join(&rel_file);
        let Ok(content) = std::fs::read_to_string(&full) else {
            continue;
        };
        for (i, line) in content.lines().enumerate() {
            if line.to_lowercase().contains(&needle) {
                let clipped: String = line.chars().take(160).collect();
                hits.push(format!("{rel_file}:{}: {clipped}", i + 1));
                if hits.len() >= 100 {
                    hits.push("…(match limit reached)…".to_string());
                    return Ok(hits.join("\n"));
                }
            }
        }
    }
    if hits.is_empty() {
        Ok(format!("No matches for '{pattern}'."))
    } else {
        Ok(hits.join("\n"))
    }
}

fn exec_write_file(root: &Path, args: &Value) -> Result<(String, Option<String>), String> {
    let rel = args
        .get("path")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: path")?;
    let content = args
        .get("content")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: content")?;
    let path = resolve_safe_path(root, rel)?;
    let old = std::fs::read_to_string(&path).unwrap_or_default();
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    std::fs::write(&path, content).map_err(|e| format!("Failed writing {rel}: {e}"))?;
    let diff = context_diff(rel, &old, content, 2);
    Ok((format!("Wrote {} byte(s) to {rel}.", content.len()), Some(diff)))
}

fn exec_edit_file(root: &Path, args: &Value) -> Result<(String, Option<String>), String> {
    let rel = args
        .get("path")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: path")?;
    let target = args
        .get("target")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: target")?;
    let replacement = args
        .get("replacement")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: replacement")?;
    let path = resolve_safe_path(root, rel)?;
    let old = std::fs::read_to_string(&path).map_err(|e| format!("Failed reading {rel}: {e}"))?;
    let count = old.matches(target).count();
    if count == 0 {
        return Err(format!("Target snippet not found in {rel}."));
    }
    let updated = old.replace(target, replacement);
    std::fs::write(&path, &updated).map_err(|e| format!("Failed writing {rel}: {e}"))?;
    let diff = context_diff(rel, &old, &updated, 2);
    Ok((
        format!("Updated {count} occurrence(s) in {rel}."),
        Some(diff),
    ))
}

async fn exec_run_command(
    root: &Path,
    args: &Value,
    cancel: CancellationToken,
) -> Result<String, String> {
    let cmd = args
        .get("command")
        .and_then(Value::as_str)
        .ok_or("Missing required parameter: command")?;

    let child_fut = Command::new("bash")
        .arg("-c")
        .arg(cmd)
        .current_dir(root)
        .output();

    let output = tokio::select! {
        _ = cancel.cancelled() => return Err("Command cancelled.".to_string()),
        res = tokio::time::timeout(Duration::from_secs(COMMAND_TIMEOUT_SECS), child_fut) => {
            res.map_err(|_| format!("Command timed out after {COMMAND_TIMEOUT_SECS}s."))?
               .map_err(|e| format!("Failed to spawn command: {e}"))?
        }
    };

    let stdout = String::from_utf8_lossy(&output.stdout);
    let stderr = String::from_utf8_lossy(&output.stderr);
    let code = output.status.code().unwrap_or(-1);
    let mut out = format!("exit_code: {code}\n");
    if !stdout.is_empty() {
        out.push_str(&format!("stdout:\n{stdout}\n"));
    }
    if !stderr.is_empty() {
        out.push_str(&format!("stderr:\n{stderr}\n"));
    }
    Ok(out.trim_end().to_string())
}
