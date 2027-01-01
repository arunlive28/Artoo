# Artoo — Phase 1 (Complete)

Phase 1 delivers a fully functional, local-first Linux desktop agent app built on **Flutter 3.47.7** and **Rust 1.100.1** connected via **`flutter_rust_bridge` v2.13.0**.

## Feature Checklist vs Original Spec

| # | Requirement | Status | Where It Lives |
|---:|---|---|---|
| 1 | Animated robot face (`simple`, `fx`, `3d`) | Complete | `flutter/lib/features/face/` (`fayazara/robot-heads` pure `CustomPainter` port) |
| 2 | Flutter + Rust architecture | Complete | `rust/crates/{artoo_core,artoo_ffi}` + `flutter/` via `flutter_rust_bridge` v2.13.0 |
| 3 | `imageGEN` theme library | Complete | Copied & polished in `flutter/lib/themes/app_themes.dart` (`imageGEN` untouched) |
| 4 | OpenAI-compatible API endpoint | Complete | `rust/crates/artoo_core/src/llm/mod.rs` + `ProviderSettingsDialog` |
| 5 | Layered System Prompt | Complete | `rust/crates/artoo_core/src/context/mod.rs` + `BudgetAndPromptDialog` |
| 6 | AnythingLLM-style automatic compaction | Complete | `rust/crates/artoo_core/src/compaction/mod.rs` + `CompactionDivider` |
| 7 | Per-slot context window budgeting | Complete | `context/mod.rs` (`tiktoken-rs` + EMA calibration) + `ContextBudgetPanel` |
| 8 | Full history saved outside context + search | Complete | `storage/mod.rs` (SQLite WAL + FTS5 BM25 + JSON/MD export/import) |
| 9 | Tool calls & permissions | Complete | `tools/mod.rs` (10 built-in tools + `allow`/`ask`/`deny`) + `ToolCallCard` / `ToolApprovalCard` |
| 10 | Two modes: Chat & Action (`Plan` / `Build`) | Complete | Top bar switcher, `Ctrl+Tab` cycle, workspace bar, **Switch to Build** pill |

## Milestones Delivered

### M1 — Foundation, Theme & Bridge
- Installed Rust (`rustc 1.100.1`, `cargo 1.100.1`) and `flutter_rust_bridge_codegen 2.13.0`.
- Scaffolded the Flutter Linux desktop app and Rust workspace (`artoo_core`, `artoo_ffi`).
- Copied `app_themes.dart` from `imageGEN` with local cleanups (`withOpacity` → `withValues(alpha:)`, optional `StyledSurface` sizing/border override, and `ArtooSemanticColors`).
- Configured `flutter/linux/CMakeLists.txt` to build `libartoo_ffi.so` automatically and bundle it into `bundle/lib/`.
- Persisted selected theme ID via `shared_preferences`.

### M2 — Full-History Transcript Store & OpenAI-Compatible SSE
- Embedded SQLite (bundled, WAL mode) at `~/.local/share/artoo/transcripts.db`.
- Tables: `sessions`, `messages`, `compactions`, `artifacts`, `provider_profiles`, `app_settings`, plus `messages_fts` (`fts5`, `porter unicode61` tokenizer, sync triggers).
- Safe FTS5 query sanitizer (handles punctuation and hyphenated terms cleanly without syntax errors).
- Session CRUD, auto-titling from first user message, JSON snapshot export/import, and Markdown export.
- Streaming SSE client (`reqwest` + `rustls`, no system OpenSSL dependency) supporting `delta.content`, `delta.reasoning_content`, streamed `delta.tool_calls` reassembly by `index`, `usage` extraction, `GET /models`, and instant `CancellationToken` abort.
- Flutter `MessageBubble` with copy button, collapsible `Reasoning` block, and fenced code formatting.

### M3 — Context Window Budgeter & AnythingLLM-Style Auto-Compaction
- Cached `tiktoken-rs` (`cl100k_base`) token counter with persisted EMA calibration factor (`token_calibration_factor`) learned from API-returned `usage.prompt_tokens`.
- Configurable `ContextBudgetConfig` (slot shares, `compaction_threshold` default `0.85`, `min_verbatim_messages` default `4`).
- Layered system prompt composer: base prompt + mode addendum + transcript-recall instructions + `<pinned_memory>` + `<conversation_summary>`.
- Pair-safe compaction splitter that never orphans `role == "tool"` messages from their matching `assistant(tool_calls)` message.
- Rolling LLM summarizer (supports optional `compaction_model` override) with deterministic extractive fallback on failure.
- Manual `/compact` command, **Compact** button, **Inspect** next-request JSON modal, stacked color-coded **Context Window** bar, and clickable wavy `Chat summarized` inline divider with inspect/edit dialog.

### M4 — Tool Calling, Recall & OpenCode-Style Modes
- 10 built-in tools:
  - Transcript recall (all modes): `search_transcript`, `read_transcript_range`, `get_tool_output`, `list_compactions`
  - Read-only workspace (`Plan` & `Build`): `list_files`, `read_file`, `grep_search`
  - Mutating workspace (`Build`; `Plan` restricted to `.artoo/plans/*.md`): `write_file`, `edit_file` (with diff preview), `run_command` (30s timeout, destructive pattern blocklist)
- Multi-step tool loop (up to 20 steps per turn) with **mid-turn compaction** and real `Tools` slot token counting.
- Workspace containment guard (`resolve_safe_path`) and oversized output spooling (> 8 KB saved into `artifacts` table).
- Interactive `ToolApprovalCard` (`Allow Once`, `Allow for Session`, `Deny`) and `ToolCallCard` with line-highlighted `DiffPreviewBox`.

### M5 — Native `fayazara/robot-heads` Port (`CustomPainter`)
- Direct Dart port of `fayazara/robot-heads` (MIT, pure 2D Canvas geometry — no WebGL/Three.js/WebView).
- 4 head shapes: `rectangle`, `square`, `circle`, `hexagon`.
- 9 animated LED-matrix faces: `idle`, `thinking`, `searching`, `listening`, `speaking`, `working`, `happy`, `error`, `sleeping`.
- 3 live-switchable render tiers:
  - `simple`: flat bezel + crisp LED matrix
  - `fx`: LED bloom, glitch cross-fade transitions, beacon halo & springy antenna
  - `3d` (`volumetric3d`): quad-mesh glossy shell, ACES studio lighting, knob ears, antenna collar, recessed screen glass parallax, back-panel vents when spinning, floor shadow, pointer gaze tracking, and click-to-hop-and-spin
- Synced live to all 11 `imageGEN` themes via `context.palette`.

## Verification Baseline

- `cargo test -p artoo_core` → **7 passed, 0 failed** (zero warnings)
- `flutter analyze` → **0 issues**
- `flutter test` → **All tests passed** (`flutter/test/widget_test.dart`)
- `flutter build linux --debug` → **`build/linux/x64/debug/bundle/artoo`**
