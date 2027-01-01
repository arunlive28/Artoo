# Artoo — Technical Guide

This guide documents Artoo's actual Phase 1 architecture, data flow, storage schema, bridge workflow, and troubleshooting tips.

---

## 1. Architecture Overview

```text
┌─────────────────────────────────────────────────────────────────────────┐
│ Flutter Desktop UI (Dart 3.13.5, Flutter 3.47.7)                        │
│ • app_shell.dart (layout, composer, sessions, mode bar, live events)    │
│ • RobotHeadWidget (CustomPainter port of fayazara/robot-heads)          │
│ • app_themes.dart (11 palettes, 6 SurfaceKinds, ArtooSemanticColors)    │
│ • ArtooBackend interface (decouples UI & widget tests from .so)         │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ flutter_rust_bridge v2.13.0
                                │ (libartoo_ffi.so in bundle/lib/)
┌───────────────────────────────▼─────────────────────────────────────────┐
│ Rust FFI Crate: artoo_ffi                                               │
│ • src/api.rs — wire DTOs (ApiAgentEvent, ApiMessage, ApiSession, ...)   │
│ • OnceLock<ArtooEngine> singleton                                       │
│ • src/frb_generated.rs — generated glue                                 │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │
┌───────────────────────────────▼─────────────────────────────────────────┐
│ Rust Core Crate: artoo_core (pure Rust, unit-tested without Flutter)    │
│ • storage/mod.rs     — SQLite WAL + FTS5 + artifacts + export/import    │
│ • llm/mod.rs         — OpenAI-compatible SSE client + /models           │
│ • context/mod.rs     — tiktoken-rs + EMA calibration + slot budgeter    │
│ • compaction/mod.rs  — pair-safe split + rolling LLM/fallback summary   │
│ • tools/mod.rs       — 10 built-in tools + permissions + path guard     │
│ • engine/mod.rs      — multi-step loop, mid-turn compaction, cancels    │
└─────────────────────────────────────────────────────────────────────────┘
```

### Design Principles
- **Rust owns state & side effects:** SQLite writes, HTTP/SSE streaming, token counting, compaction, tool execution, and cancellation all live in `artoo_core`.
- **Flutter owns presentation:** Theme rendering, streaming message display, diff highlighting, approval cards, and the 60fps `RobotHeadWidget` animation.
- **Non-destructive history:** Messages are *never* deleted during compaction. Only the model request payload is trimmed.
- **No WebView / No OpenSSL:** Uses `reqwest` with `rustls-tls`, `rusqlite` with `bundled` SQLite, and pure Flutter `CustomPainter`.

---

## 2. Repository & Key Files

### Rust (`Artoo/rust/`)
| Path | Responsibility |
|---|---|
| `Cargo.toml` | Workspace defining `artoo_core` and `artoo_ffi` (`edition = "2021"`, `resolver = "2"`). |
| `crates/artoo_core/src/lib.rs` | Top-level enums (`AgentMode`, `RobotHeadState`, `AgentEvent`) and unit/async tests (7 tests). |
| `crates/artoo_core/src/storage/mod.rs` | SQLite WAL + FTS5 store, CRUD for sessions/messages/compactions/artifacts/profiles/settings, JSON & Markdown export/import. |
| `crates/artoo_core/src/llm/mod.rs` | `OpenAiClient` (`list_models`, `stream_chat`) and `parse_sse_line` (`delta.content`, `delta.reasoning_content`, `delta.tool_calls`, `usage`, `[DONE]`). |
| `crates/artoo_core/src/context/mod.rs` | `tiktoken-rs` (`cl100k_base`) token counter, EMA calibration updater, layered system prompt composer, `assemble_context`. |
| `crates/artoo_core/src/compaction/mod.rs` | `select_compaction_split` (tool-call pair-safe), rolling prompt builder, `generate_compaction`, `fallback_extractive_summary`. |
| `crates/artoo_core/src/tools/mod.rs` | `schemas_for_mode`, `evaluate_permission`, `resolve_safe_path`, `simple_diff`, `spool_if_large`, and all 10 tool executors. |
| `crates/artoo_core/src/engine/mod.rs` | `ArtooEngine`: active `CancellationToken`, pending `oneshot` approval map, per-session allowlist, `/compact`, multi-step tool loop (`MAX_TOOL_STEPS = 20`). |
| `crates/artoo_ffi/src/api.rs` | Public `frb` v2 API functions and wire DTO structs/enums (with `From` conversions to `artoo_core`). |

### Flutter (`Artoo/flutter/`)
| Path | Responsibility |
|---|---|
| `flutter_rust_bridge.yaml` | Codegen config (`rust_input: crate::api`, `rust_root: ../rust/crates/artoo_ffi`, `dart_output: lib/src/rust`). |
| `linux/CMakeLists.txt` | Invokes `cargo build -p artoo_ffi` and installs `libartoo_ffi.so` into `bundle/lib/` (loaded via `$ORIGIN/lib` RPATH). |
| `lib/main.dart` | Loads `lib/libartoo_ffi.so` relative to `Platform.resolvedExecutable`, initializes `RustLib`, restores persisted theme ID. |
| `lib/core/artoo_backend.dart` | Abstract `ArtooBackend` + `RustArtooBackend` implementation (allows `_FakeBackend` in widget tests). |
| `lib/themes/app_themes.dart` | Copied from `imageGEN/Flutter/lib/themes/app_themes.dart` with `withValues(alpha:)`, `StyledSurface` sizing/border props, and `ArtooSemanticColors`. |
| `lib/app/app_shell.dart` | Main 3-pane desktop layout, `Ctrl+Tab` mode cycle, workspace bar, composer, FTS5 search, export/import, live event reducer. |
| `lib/features/chat/message_bubble.dart` | Streaming/persisted bubbles, copy action, collapsible reasoning block, fenced code formatting. |
| `lib/features/chat/compaction_divider.dart` | Wavy `Chat summarized` divider + `CompactionInspectDialog` (inspect/edit rolling summary). |
| `lib/features/context/context_panel.dart` | Stacked token bar (`Sys`, `Tools`, `Mem`, `Sum`, `Tail`), **Compact** / **Inspect** / **Prompt** controls & dialogs. |
| `lib/features/settings/provider_settings_dialog.dart` | Endpoint URL, API key, model + **Fetch Models**, compaction model override, context window, max output, temperature. |
| `lib/features/tools/tool_call_card.dart` | `ToolCallCard`, `ToolApprovalCard` (`Allow Once`, `Allow for Session`, `Deny`), `DiffPreviewBox`. |
| `lib/features/face/*.dart` | Direct `CustomPainter` port of `fayazara/robot-heads` (MIT). |

---

## 3. Data & Persistence (SQLite WAL + FTS5)

Default database location on Linux:

```text
~/.local/share/artoo/transcripts.db
```

PRAGMAs enabled on open: `journal_mode = WAL`, `synchronous = NORMAL`, `foreign_keys = ON`, `busy_timeout = 5000`.

### Tables
- **`sessions`**: `id`, `title`, `mode` (`chat`/`plan`/`build`), `workspace_path`, `system_prompt_id`, `provider_profile_id`, `created_at`, `updated_at`
- **`messages`**: `id` (rowid), `session_id`, `seq` (unique monotonic per session), `role`, `content`, `reasoning_content`, `tool_calls_json`, `tool_call_id`, `token_estimate`, `created_at`
- **`compactions`**: `id`, `session_id`, `start_seq`, `end_seq`, `summary_text`, `tokens_before`, `tokens_after`, `model_used`, `created_at`
- **`artifacts`**: `id`, `session_id`, `message_seq`, `kind`, `mime`, `byte_len`, `content`, `created_at`
- **`provider_profiles`**: `id`, `name`, `base_url`, `api_key`, `model`, `compaction_model`, `context_window_tokens`, `max_output_tokens`, `temperature`, `updated_at`
- **`app_settings`**: `key`, `value` — stores:
  - `active_provider_id`
  - `context_budget_config` (JSON)
  - `base_system_prompt`
  - `pinned_memory`
  - `token_calibration_factor` (float string)
- **`messages_fts`**: FTS5 virtual table (`content='messages'`, `content_rowid='id'`, `tokenize='porter unicode61'`) kept synchronized by `AFTER INSERT`, `AFTER DELETE`, and `AFTER UPDATE` triggers.

> **Security note (Phase 1):** `provider_profiles.api_key` is stored in SQLite on disk; Phase 2 moves API keys to the Linux OS keyring (`libsecret`).

---

## 4. Context Budgeting & Automatic Compaction

Before every API call (both initial turns and each tool-loop iteration):

1. Compute usable input budget:
   ```text
   usable_input_budget = max(256, context_window_tokens - max_output_tokens - safety_margin)
   ```
   where `safety_margin = ceil(context_window_tokens * safety_margin_share)` (default 5%).
2. Compose layered system message:
   - Base system prompt (`app_settings.base_system_prompt`)
   - Mode addendum (`Chat` / `Action: Plan` / `Action: Build`)
   - Transcript recall instruction (informs the model about `<conversation_summary>` and `#seq` recall)
   - `<pinned_memory>` (if non-empty)
   - `<conversation_summary range="#start..#end" model="...">` (latest compaction row, if any)
3. Select verbatim tail: all messages where `seq > latest_compaction.end_seq`.
4. Count tokens with `tiktoken-rs` (`cl100k_base`) × `calibration_factor` (clamped `[0.5, 2.5]`).
   - Whenever the API returns `usage.prompt_tokens` (and raw estimate ≥ 20), update via EMA: `new = current * 0.7 + observed * 0.3`.
5. If `fill_ratio >= compaction_threshold` (default `0.85`) and `tail.len() > min_verbatim_messages` (default `4`):
   - Call `select_compaction_split` (walks backward if the tail would start on `role == "tool"` so tool-call/result pairs never split).
   - Call the active model (or `compaction_model` override) with temperature `0.2` and max output clamped to `[256, 1024]`.
   - If the summary call fails or returns empty text, save `fallback_extractive_summary` so long chats never deadlock.
   - Insert into `compactions`, emit `CompactionCreated` + `BudgetUpdated`, and re-assemble the trimmed request.

Use **Inspect** in the Context Window panel to view the exact JSON payload (including `tools`, `messages`, and `budget_report`) that will be sent next.

---

## 5. Tool Calling, Modes & Permissions

| Tool | Chat | Action: Plan | Action: Build | Permission Rule |
|---|:---:|:---:|:---:|---|
| `search_transcript` | Yes | Yes | Yes | `Allow` |
| `read_transcript_range` | Yes | Yes | Yes | `Allow` |
| `get_tool_output` | Yes | Yes | Yes | `Allow` |
| `list_compactions` | Yes | Yes | Yes | `Allow` |
| `list_files` | No | Yes | Yes | `Allow` (workspace-scoped) |
| `read_file` | No | Yes | Yes | `Allow` (workspace-scoped) |
| `grep_search` | No | Yes | Yes | `Allow` (workspace-scoped) |
| `write_file` | No | `.artoo/plans/*.md` only | Yes | `Ask` (other paths `Deny` in Plan) |
| `edit_file` | No | No | Yes | `Ask` (with diff preview) |
| `run_command` | No | No | Yes | `Ask` (destructive patterns `Deny`) |

- **Output spooling:** Any tool output exceeding **8,192 bytes** is saved into `artifacts` and replaced with a head/tail preview plus `artifact_id` for `get_tool_output`.
- **Path containment:** `resolve_safe_path` canonicalizes paths and rejects `..` or absolute paths escaping the session's `workspace_path`.
- **Approval flow:** `Ask` creates a `tokio::sync::oneshot` channel keyed by `call_id`, emits `ToolApprovalRequired`, pauses the tool loop, and waits for `respond_tool_approval(call_id, choice, feedback)` (or cancellation).

---

## 6. `RobotHeadWidget` (`CustomPainter` Port)

Direct Dart port of `fayazara/robot-heads` (MIT, Copyright (c) 2026 Fayaz Ahmed):
- **Pure 2D canvas math:** Convex polygon outline + corner arcs (`HeadShapeData`), rolled-edge quad mesh (`buildBodyMesh`), lathe ears & collar (`buildLatheMesh`), orthographic projection + back-face culling (`nz < -0.03`), painter's-algorithm depth sort.
- **Physically-inspired lighting:** `HeadMaterial` + `shadeColor` evaluate studio key/fill/back lights, Fresnel clear coat, overhead softbox, and an ACES-like tone curve.
- **Animation rig:** `RobotSim` uses damped springs (`yaw`, `pitch`, `roll`, `squash`, `antX`, `antZ`) stepped at ≤ 1/120 s sub-steps, plus random blinks, hops with full 360° spin on tap, and pointer gaze tracking.
- **Theme sync:** Shell, trim, and LED base colors are derived dynamically from `context.palette` (`surface`, `accentA`, `accentB`, `isDark`).
- **Performance:** Wrapped in `RepaintBoundary`. Switch to `simple` or `fx` tiers under the avatar for lower CPU usage.

---

## 7. Development Workflow

### Changing the Rust ↔ Flutter API
1. Edit types or `pub` functions in `rust/crates/artoo_ffi/src/api.rs` (keep wire DTOs in `api.rs` so `frb` generates rich Dart classes/freezed unions instead of opaque pointers).
2. Run codegen:
   ```bash
   cd flutter
   export PATH="$HOME/.cargo/bin:$PATH"
   flutter_rust_bridge_codegen generate
   ```
3. Update `flutter/lib/core/artoo_backend.dart` and its fake in `flutter/test/widget_test.dart`.
4. Verify:
   ```bash
   cd ../rust && cargo test -p artoo_core
   cd ../flutter && flutter analyze && flutter test && flutter build linux --debug
   ```

### Release Build
```bash
cd flutter
flutter build linux --release
# Output: build/linux/x64/release/bundle/artoo
```

---

## 8. Troubleshooting

- **`cargo not found` during CMake build:** Ensure `~/.cargo/bin` is on `$PATH` (CMake also searches `$ENV{HOME}/.cargo/bin`).
- **Codegen mismatch error at launch:** `flutter_rust_bridge` runtime version must match `codegen` (`2.13.0` in both `artoo_ffi/Cargo.toml` and `flutter/pubspec.yaml`). Re-run `flutter_rust_bridge_codegen generate`.
- **Empty or failing `/models` fetch:** Verify the base URL includes `/v1` (e.g., `http://127.0.0.1:11434/v1` for Ollama, `http://127.0.0.1:8080/v1` for llama.cpp server).
- **Resetting local data:** Close Artoo and delete/move `~/.local/share/artoo/transcripts.db` (and `-wal`/`-shm` sidecars) to start from a clean DB.
- **Widget tests hanging with `pumpAndSettle()`:** `RobotHeadWidget` runs a continuous `Ticker`; use `tester.pump(const Duration(milliseconds: ...))` in tests that mount `AppShell`.
