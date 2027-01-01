//! Artoo core engine.
//!
//! Phase 1 modules:
//! - `storage` (M2–M4): SQLite WAL + FTS5 full-history transcript, sessions, artifacts, export/import
//! - `llm` (M2): OpenAI-compatible SSE streaming client & model discovery
//! - `context` (M3): Token counting (`tiktoken-rs` + API calibration) & per-slot budgeter
//! - `compaction` (M3): AnythingLLM-style 85% automatic + `/compact` rolling summarization
//! - `tools` (M4): Tool registry, transcript recall tools, workspace tools & permission gate
//! - `engine` (M2–M4): Multi-step turn orchestrator emitting typed `AgentEvent` updates

pub mod compaction;
pub mod context;
pub mod engine;
pub mod llm;
pub mod mcp;
pub mod storage;
pub mod tools;

use serde::{Deserialize, Serialize};

use crate::context::ContextBudgetReport;
use crate::storage::CompactionRecord;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum AgentMode {
    Chat,
    Plan,
    Build,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum RobotHeadState {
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

#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum AgentEvent {
    Status {
        message: String,
    },
    FaceState(RobotHeadState),
    UserSaved {
        seq: i64,
        content: String,
        created_at: i64,
    },
    CompactingStarted,
    CompactionCreated(CompactionRecord),
    BudgetUpdated(ContextBudgetReport),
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
    TextDelta {
        delta: String,
    },
    ReasoningDelta {
        delta: String,
    },
    Usage {
        prompt_tokens: u32,
        completion_tokens: u32,
    },
    AssistantSaved {
        seq: i64,
    },
    Error {
        message: String,
    },
    Done,
}

#[cfg(test)]
mod tests {
    use std::collections::HashSet;

    use serde_json::json;
    use tokio_util::sync::CancellationToken;

    use super::compaction::{fallback_extractive_summary, select_compaction_split};
    use super::context::{
        assemble_context, count_tokens_raw, update_calibration, ContextBudgetConfig,
    };
    use super::llm::{parse_sse_line, StreamChunk};
    use super::storage::{MessageRecord, NewMessage, ProviderProfile, TranscriptStore};
    use super::tools::{
        evaluate_permission, execute_tool, resolve_safe_path, schemas_for_mode, PermissionDecision,
    };
    use super::AgentMode;

    #[test]
    fn sqlite_fts5_transcript_and_export_roundtrip() {
        let store = TranscriptStore::open_in_memory().expect("open memory db");
        let s1 = store
            .create_session(Some("Architecture"), AgentMode::Plan, Some("/tmp/repo"), None)
            .expect("create session");

        let m1 = store
            .append_message(
                &s1.id,
                &NewMessage {
                    role: "user".to_string(),
                    content: "Let us use SQLite FTS5 for searching old transcripts".to_string(),
                    reasoning_content: None,
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 12,
                },
            )
            .expect("append m1");
        assert_eq!(m1.seq, 1);

        let m2 = store
            .append_message(
                &s1.id,
                &NewMessage {
                    role: "assistant".to_string(),
                    content: "Great choice! BM25 ranking keeps recall fast and offline.".to_string(),
                    reasoning_content: Some("Consider trigram vs porter tokenizer.".to_string()),
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 14,
                },
            )
            .expect("append m2");
        assert_eq!(m2.seq, 2);

        let hits = store
            .search_transcript("BM25 recall", Some(&s1.id), 10)
            .expect("fts search");
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].seq, 2);

        let safe_hits = store
            .search_transcript("FTS5: old-transcripts", None, 10)
            .expect("sanitized search");
        assert_eq!(safe_hits.len(), 1);
        assert_eq!(safe_hits[0].seq, 1);

        let no_hits = store
            .search_transcript("FTS5: nonexistent", None, 10)
            .expect("non-matching search");
        assert_eq!(no_hits.len(), 0);

        let comp = store
            .insert_compaction(&s1.id, 1, 1, "Summary of #1", 12, 4, "test-model")
            .expect("insert compaction");
        assert_eq!(comp.end_seq, 1);

        let exported = store.export_session_json(&s1.id).expect("export json");
        let imported = store.import_session_json(&exported).expect("import json");
        assert_ne!(imported.id, s1.id);
        assert_eq!(imported.message_count, 2);

        let md = store.export_session_markdown(&s1.id).expect("export md");
        assert!(md.contains("BM25 ranking"));
    }

    #[test]
    fn provider_profile_upsert_works() {
        let store = TranscriptStore::open_in_memory().expect("open memory db");
        let p = ProviderProfile {
            id: "local".to_string(),
            name: "Ollama".to_string(),
            base_url: "http://127.0.0.1:11434/v1".to_string(),
            api_key: String::new(),
            model: "qwen2.5-coder:14b".to_string(),
            compaction_model: None,
            embedding_model: Some("nomic-embed-text".to_string()),
            context_window_tokens: 32768,
            max_output_tokens: 4096,
            temperature: 0.4,
        };
        store.save_provider_profile(&p).expect("save profile");
        let list = store.list_provider_profiles().expect("list profiles");
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].model, "qwen2.5-coder:14b");
    }

    #[test]
    fn sse_parser_handles_content_reasoning_tools_usage_and_done() {
        let content_line = r#"data: {"choices":[{"delta":{"content":"Hello "}}]}"#;
        let parsed = parse_sse_line(content_line).unwrap();
        assert!(matches!(&parsed[0], StreamChunk::ContentDelta(s) if s == "Hello "));

        let reasoning_line =
            r#"data: {"choices":[{"delta":{"reasoning_content":"Thinking..."}}]}"#;
        let parsed = parse_sse_line(reasoning_line).unwrap();
        assert!(matches!(&parsed[0], StreamChunk::ReasoningDelta(s) if s == "Thinking..."));

        let tool_line = r#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"search_transcript","arguments":"{\"query\":"}}]}}]}"#;
        let parsed = parse_sse_line(tool_line).unwrap();
        assert!(matches!(
            &parsed[0],
            StreamChunk::ToolCallDelta { index: 0, id: Some(id), name: Some(n), arguments_delta: Some(_) }
            if id == "call_1" && n == "search_transcript"
        ));

        let usage_line = r#"data: {"choices":[],"usage":{"prompt_tokens":120,"completion_tokens":45,"total_tokens":165}}"#;
        let parsed = parse_sse_line(usage_line).unwrap();
        assert!(matches!(
            &parsed[0],
            StreamChunk::Usage(u) if u.prompt_tokens == 120 && u.completion_tokens == 45
        ));

        assert!(matches!(
            parse_sse_line("data: [DONE]").unwrap()[0],
            StreamChunk::Done
        ));
    }

    #[test]
    fn compaction_splitter_never_orphans_tool_messages() {
        let make_msg = |seq: i64, role: &str| MessageRecord {
            seq,
            session_id: "s1".to_string(),
            role: role.to_string(),
            content: format!("msg {seq}"),
            reasoning_content: None,
            tool_calls_json: None,
            tool_call_id: None,
            token_estimate: 5,
            pinned: false,
            created_at: seq,
        };
        let msgs = vec![
            make_msg(1, "user"),
            make_msg(2, "assistant"),
            make_msg(3, "tool"),
            make_msg(4, "tool"),
            make_msg(5, "assistant"),
        ];
        let split = select_compaction_split(&msgs, 3).expect("should split");
        assert_eq!(split.to_summarize.len(), 1);
        assert_eq!(split.verbatim_tail_start_seq, 2);

        let fallback = fallback_extractive_summary(None, &split.to_summarize);
        assert!(fallback.contains("#1"));
    }

    #[test]
    fn context_budgeter_triggers_compaction_and_trims_history() {
        assert!(count_tokens_raw("Hello, Artoo world!") > 0);
        let calibrated = update_calibration(1.0, 100, 130);
        assert!(calibrated > 1.0 && calibrated < 1.3);

        let store = TranscriptStore::open_in_memory().unwrap();
        let s = store
            .create_session(Some("Long Chat"), AgentMode::Chat, None, None)
            .unwrap();
        for i in 0..8 {
            store
                .append_message(
                    &s.id,
                    &NewMessage {
                        role: if i % 2 == 0 { "user" } else { "assistant" }.to_string(),
                        content: "word ".repeat(60),
                        reasoning_content: None,
                        tool_calls_json: None,
                        tool_call_id: None,
                        token_estimate: 60,
                    },
                )
                .unwrap();
        }
        let all = store.list_messages(&s.id, None, None).unwrap();
        let cfg = ContextBudgetConfig {
            compaction_threshold: 0.85,
            min_verbatim_messages: 2,
            ..Default::default()
        };

        let over = assemble_context(
            "You are Artoo.",
            AgentMode::Chat,
            "",
            &all,
            None,
            None,
            None,
            512,
            128,
            &cfg,
            1.0,
        );
        assert!(over.report.needs_compaction);

        let comp = store
            .insert_compaction(&s.id, 1, 6, "Key decisions from turns 1-6", 360, 10, "test")
            .unwrap();
        let trimmed = assemble_context(
            "You are Artoo.",
            AgentMode::Chat,
            "Always prefer Rust.",
            &all,
            Some(&comp),
            None,
            None,
            4096,
            512,
            &cfg,
            1.0,
        );
        assert_eq!(trimmed.report.compacted_messages, 6);
        assert_eq!(trimmed.report.sent_verbatim_messages, 2);
        assert!(trimmed.messages[0]
            .content
            .as_deref()
            .unwrap()
            .contains("<conversation_summary"));
    }

    #[test]
    fn permission_matrix_and_workspace_containment() {
        let allows = HashSet::new();
        assert_eq!(schemas_for_mode(AgentMode::Chat).len(), 4);
        assert!(schemas_for_mode(AgentMode::Build).len() > schemas_for_mode(AgentMode::Plan).len());

        // Plan denies repo writes, asks for .artoo/plans/*.md
        let (d, _) = evaluate_permission(
            AgentMode::Plan,
            "write_file",
            &json!({"path": "src/main.rs"}),
            &allows,
        );
        assert_eq!(d, PermissionDecision::Deny);
        let (d2, _) = evaluate_permission(
            AgentMode::Plan,
            "write_file",
            &json!({"path": ".artoo/plans/fix.md"}),
            &allows,
        );
        assert_eq!(d2, PermissionDecision::Ask);

        // Destructive commands always denied even in Build mode
        let (d3, _) = evaluate_permission(
            AgentMode::Build,
            "run_command",
            &json!({"command": "rm -rf /"}),
            &allows,
        );
        assert_eq!(d3, PermissionDecision::Deny);

        // Path traversal rejected
        let tmp = std::env::temp_dir();
        assert!(resolve_safe_path(&tmp, "../../etc/passwd").is_err());
    }

    #[tokio::test]
    async fn transcript_and_workspace_tools_execute_and_spool_large_outputs() {
        let store = TranscriptStore::open_in_memory().unwrap();
        let s = store
            .create_session(Some("Tools Test"), AgentMode::Build, None, None)
            .unwrap();
        store
            .append_message(
                &s.id,
                &NewMessage {
                    role: "user".to_string(),
                    content: "Remember the secret codename Zephyr42".to_string(),
                    reasoning_content: None,
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 8,
                },
            )
            .unwrap();

        let search_out = execute_tool(
            &store,
            &s.id,
            None,
            "search_transcript",
            &json!({"query": "Zephyr42"}),
            CancellationToken::new(),
        )
        .await;
        assert!(search_out.ok);
        assert!(search_out.output.contains("Zephyr42"));

        // Temp workspace write/edit/read/grep roundtrip + oversized artifact spooling
        let ws = std::env::temp_dir().join(format!("artoo_tool_test_{}", s.id));
        let _ = std::fs::remove_dir_all(&ws);
        std::fs::create_dir_all(&ws).unwrap();

        let w = execute_tool(
            &store,
            &s.id,
            Some(&ws),
            "write_file",
            &json!({"path": "hello.txt", "content": "alpha beta\n"}),
            CancellationToken::new(),
        )
        .await;
        assert!(w.ok);
        assert!(w.diff_preview.is_some());

        let e = execute_tool(
            &store,
            &s.id,
            Some(&ws),
            "edit_file",
            &json!({"path": "hello.txt", "target": "beta", "replacement": "gamma"}),
            CancellationToken::new(),
        )
        .await;
        assert!(e.ok);
        assert!(e.diff_preview.unwrap().contains("+ alpha gamma"));

        let g = execute_tool(
            &store,
            &s.id,
            Some(&ws),
            "grep_search",
            &json!({"pattern": "GAMMA"}),
            CancellationToken::new(),
        )
        .await;
        assert!(g.ok && g.output.contains("hello.txt:1"));

        // Oversized file triggers artifact spooling + get_tool_output slice
        let big = "line_data_0123456789\n".repeat(600);
        std::fs::write(ws.join("big.txt"), &big).unwrap();
        let r = execute_tool(
            &store,
            &s.id,
            Some(&ws),
            "read_file",
            &json!({"path": "big.txt", "start_line": 1, "end_line": 600}),
            CancellationToken::new(),
        )
        .await;
        assert!(r.ok);
        let art_id = r.artifact_id.expect("large output should spool artifact");
        let slice = execute_tool(
            &store,
            &s.id,
            Some(&ws),
            "get_tool_output",
            &json!({"artifact_id": art_id, "offset": 0, "limit": 120}),
            CancellationToken::new(),
        )
        .await;
        assert!(slice.ok && slice.output.contains("line_data_0123456789"));

        let _ = std::fs::remove_dir_all(&ws);
    }

    #[test]
    fn embeddings_cosine_and_rrf_hybrid_fusion() {
        use super::storage::{cosine_similarity, decode_f32_le, encode_f32_le};

        let store = TranscriptStore::open_in_memory().unwrap();
        let s = store
            .create_session(Some("Memory"), AgentMode::Chat, None, None)
            .unwrap();
        let m1 = store
            .append_message(
                &s.id,
                &NewMessage {
                    role: "user".to_string(),
                    content: "SQLite full text indexing keeps recall quick".to_string(),
                    reasoning_content: None,
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 10,
                },
            )
            .unwrap();
        let m2 = store
            .append_message(
                &s.id,
                &NewMessage {
                    role: "assistant".to_string(),
                    content: "Local vector math finds conceptually related notes".to_string(),
                    reasoning_content: None,
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 10,
                },
            )
            .unwrap();

        let v1 = vec![0.9_f32, 0.1, 0.0];
        let v2 = vec![0.8_f32, 0.6, 0.0];
        assert!((cosine_similarity(&v1, &decode_f32_le(&encode_f32_le(&v1))) - 1.0).abs() < 1e-5);

        let id1 = store.message_rowid(&s.id, m1.seq).unwrap().unwrap();
        let id2 = store.message_rowid(&s.id, m2.seq).unwrap().unwrap();
        store
            .upsert_message_embedding(id1, "test-embed", &v1)
            .unwrap();
        store
            .upsert_message_embedding(id2, "test-embed", &v2)
            .unwrap();
        assert_eq!(store.embedding_count(Some("test-embed")).unwrap(), 2);

        // Query matches m1 by BOTH keyword ("recall") and closest vector, and m2 by vector only.
        let hits = store
            .hybrid_search("recall", Some(&[0.95, 0.05, 0.0]), Some(&s.id), 5)
            .unwrap();
        assert_eq!(hits.len(), 2);
        assert_eq!(hits[0].seq, m1.seq);
        assert_eq!(hits[0].match_source, "hybrid");
        assert_eq!(hits[1].seq, m2.seq);
        assert_eq!(hits[1].match_source, "semantic");
    }

    #[test]
    fn system_prompt_presets_crud_and_session_assignment() {
        let store = TranscriptStore::open_in_memory().unwrap();
        let s = store
            .create_session(Some("Review"), AgentMode::Plan, None, None)
            .unwrap();
        let preset = store
            .save_system_prompt_preset(
                Some("rev"),
                "Strict Reviewer",
                "Find bugs and race conditions.",
            )
            .unwrap();
        assert_eq!(store.list_system_prompt_presets().unwrap().len(), 1);

        store
            .set_session_system_prompt(&s.id, Some(&preset.id))
            .unwrap();
        let loaded = store.get_session(&s.id).unwrap();
        assert_eq!(loaded.system_prompt_id.as_deref(), Some("rev"));

        // Deleting a preset cleanly unassigns it from sessions.
        store.delete_system_prompt_preset(&preset.id).unwrap();
        assert!(store.get_session(&s.id).unwrap().system_prompt_id.is_none());
        assert!(store.list_system_prompt_presets().unwrap().is_empty());
    }

    #[test]
    fn memory_slot_hard_cap_truncates_oversized_pinned_memory() {
        let huge_memory = "Important rule to remember about architecture. ".repeat(200);
        let cfg = ContextBudgetConfig {
            memory_share: 0.05,
            ..Default::default()
        };
        let assembled = assemble_context(
            "You are Artoo.",
            AgentMode::Chat,
            &huge_memory,
            &[],
            None,
            None,
            None,
            2048,
            512,
            &cfg,
            1.0,
        );
        assert!(assembled.report.memory_truncated);
        assert!(assembled.report.memory_cap > 0);
        assert!(assembled.messages[0]
            .content
            .as_deref()
            .unwrap()
            .contains("truncated to memory budget cap"));
    }

    #[test]
    fn message_pin_fork_and_delete_from_work() {
        let store = TranscriptStore::open_in_memory().unwrap();
        let s = store
            .create_session(Some("Origin"), AgentMode::Chat, None, None)
            .unwrap();
        let m1 = store
            .append_message(
                &s.id,
                &NewMessage {
                    role: "user".to_string(),
                    content: "Keep this constraint forever".to_string(),
                    reasoning_content: None,
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 6,
                },
            )
            .unwrap();
        store
            .append_message(
                &s.id,
                &NewMessage {
                    role: "assistant".to_string(),
                    content: "Understood".to_string(),
                    reasoning_content: None,
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 2,
                },
            )
            .unwrap();
        store
            .append_message(
                &s.id,
                &NewMessage {
                    role: "user".to_string(),
                    content: "Later turn".to_string(),
                    reasoning_content: None,
                    tool_calls_json: None,
                    tool_call_id: None,
                    token_estimate: 2,
                },
            )
            .unwrap();

        store.set_message_pinned(&s.id, m1.seq, true).unwrap();
        let comp = store
            .insert_compaction(&s.id, 1, 2, "Summary", 8, 2, "test")
            .unwrap();
        let all = store.list_messages(&s.id, None, None).unwrap();
        let assembled = assemble_context(
            "You are Artoo.",
            AgentMode::Chat,
            "",
            &all,
            Some(&comp),
            None,
            None,
            4096,
            512,
            &ContextBudgetConfig::default(),
            1.0,
        );
        assert!(assembled.messages[0]
            .content
            .as_deref()
            .unwrap()
            .contains("Keep this constraint forever"));

        let forked = store.fork_session_at(&s.id, 2, None).unwrap();
        assert_eq!(forked.message_count, 2);
        assert!(store.list_messages(&forked.id, None, None).unwrap()[0].pinned);

        store.delete_messages_from(&s.id, 2).unwrap();
        assert_eq!(store.list_messages(&s.id, None, None).unwrap().len(), 1);
        assert!(store.latest_compaction(&s.id).unwrap().is_none());
    }

    #[test]
    fn permission_rules_fallback_parser_and_context_diff() {
        use super::tools::{
            context_diff, evaluate_permission_with_rules, matches_glob, parse_json_tool_calls,
            PermissionRule,
        };

        assert!(matches_glob("cargo test*", "cargo test -p artoo_core"));
        assert!(!matches_glob("cargo test*", "rm -rf /tmp"));

        let rules = vec![PermissionRule {
            tool: "run_command".to_string(),
            pattern: "cargo test*".to_string(),
            decision: PermissionDecision::Allow,
        }];
        let allows = HashSet::new();
        let (d, _) = evaluate_permission_with_rules(
            AgentMode::Build,
            "run_command",
            &json!({"command": "cargo test -p artoo_core"}),
            &allows,
            &rules,
        );
        assert_eq!(d, PermissionDecision::Allow);

        // Destructive guardrail still overrides custom rules.
        let (d_block, _) = evaluate_permission_with_rules(
            AgentMode::Build,
            "run_command",
            &json!({"command": "rm -rf /"}),
            &allows,
            &[PermissionRule {
                tool: "*".to_string(),
                pattern: "*".to_string(),
                decision: PermissionDecision::Allow,
            }],
        );
        assert_eq!(d_block, PermissionDecision::Deny);

        let text = "Let me check.\n```tool_call\n{\"name\":\"read_file\",\"arguments\":{\"path\":\"Cargo.toml\"}}\n```";
        let parsed = parse_json_tool_calls(text);
        assert_eq!(parsed.len(), 1);
        assert_eq!(parsed[0].function.name, "read_file");

        let diff = context_diff("a.txt", "l1\nl2\nold\nl4\nl5", "l1\nl2\nnew\nl4\nl5", 1);
        assert!(diff.contains("  l2"));
        assert!(diff.contains("- old"));
        assert!(diff.contains("+ new"));
        assert!(diff.contains("  l4"));
    }
}
