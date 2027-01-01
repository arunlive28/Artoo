# Artoo — Roadmap (Phase 2 & Beyond)

Phase 1 gave Artoo a rock-solid local-first core, strict context budgeting, FTS5 transcript memory, tool calling, OpenCode-style modes, and an animated `CustomPainter` avatar. The phases below turn Artoo into a daily-driver multi-model AI workbench.

---

## Phase 2 — Daily-Driver Polish, Rich Content & Smarter Memory

Focus: make everyday chat, coding, and recall noticeably faster, richer, and safer.

### 2.1 Semantic + Hybrid Transcript Memory (FTS5 + Embeddings)
- Add optional embedding-backed vector search alongside existing SQLite FTS5 BM25 (via `sqlite-vec` or cosine scan stored in a `message_embeddings` table).
- Support any OpenAI-compatible `POST /embeddings` endpoint (e.g., Ollama `nomic-embed-text`, OpenAI `text-embedding-3-small`).
- Combine keyword + semantic scores using Reciprocal Rank Fusion (RRF) inside `search_transcript`.
- Add a UI badge showing whether a recall hit matched via keyword, semantic similarity, or both.

### 2.2 Multiple Provider Profiles & System Prompt Presets
- Full **profile switcher** UI in the top bar / settings (switch cleanly between Ollama, llama.cpp, OpenRouter, OpenAI, etc.) without overwriting the single `default` row.
- Named **System Prompt Profiles** (e.g., *Coding Assistant*, *Concise Tutor*, *Rust Architect*, *Reviewer*) with per-profile token counts, duplicate/delete, and per-session assignment.
- Move API keys to the OS keyring (`keyring` crate / `libsecret` on Linux) instead of storing plaintext in `provider_profiles`.

### 2.3 Rich Message Rendering & Native File Pickers
- Replace the lightweight fenced-code splitter in `MessageBubble` with full **Markdown** rendering (tables, lists, headings, inline code, links, blockquotes) plus syntax highlighting and per-code-block **Copy** button.
- Add native Linux folder/file dialogs (`file_picker` or `rfd` in Rust) for:
  - Picking the Action-mode workspace directory
  - Exporting / importing `.json` and `.md` session files directly to disk (in addition to clipboard)
  - Attaching text/code files into the chat composer

### 2.4 Persistent Context Budget Tuning & Per-Slot Hard Caps
- Expose sliders for every slot share (`system`, `tools`, `memory`, `summary`, `tail`, `safety_margin`) in `BudgetAndPromptDialog`.
- Add per-slot hard enforcement when a single pinned attachment or stale tool output threatens to crowd out the verbatim tail.
- Add live **token-per-second (tok/s)** and latency telemetry next to the status line during streaming.

### 2.5 Full Message Editing, Branching & Retry
- **Edit & Regenerate** any previous user message (creates a non-destructive branch or forks the session from `#seq`).
- **Retry** failed/cancelled turns in place.
- **Pin message** button so crucial messages stay outside compaction until unpinned.
- **Session Rename** inline in the sidebar.

### 2.6 Tooling & Permission Ergonomics
- Persistent user-editable **permission rules** (OpenCode-style `opencode.json` / TOML config: glob patterns like `bash: "cargo test *" -> allow`, `edit: "src/**" -> allow`, `bash: "git push*" -> ask`).
- Optional **JSON-block tool-call fallback parser** toggle for smaller local models that don't reliably emit OpenAI streamed `tool_calls`.
- Better unified diff viewer (context lines around `edit_file` target instead of only replaced lines) + **Undo last file edit** snapshot stack.

### 2.7 `RobotHead` Enhancements
- Persist chosen `FaceTier` (`simple` / `fx` / `3d`), `RobotHeadShape`, and antenna/shadow toggles in `shared_preferences`.
- Add optional custom shell/trim/LED color overrides per theme.
- Add subtle speaking cadence tied to actual streamed token bursts (`delta` rate) instead of fixed sine speed.
- Add click/idle easter-egg reactions and an optional compact header-bar avatar mode when the right sidebar is collapsed.

### Phase 2 Exit Criteria
- Hybrid FTS5 + embedding recall retrieves conceptually related pre-compaction turns even without exact keyword overlap.
- API keys stored securely via OS keyring on Linux.
- Markdown tables/code blocks highlight cleanly, and workspace/export/import use native file dialogs.
- Custom permission rules persist across sessions and restarts.

---

## Phase 3 — Extensibility, MCP & Multi-Modal Inputs

- **MCP (Model Context Protocol) Client** in Rust (stdio & SSE/HTTP transports) — discover external tool servers, merge their schemas into the active mode's `ToolRegistry`, and apply the same `allow`/`ask`/`deny` permission gate + `Tools` budget tracking.
- **Workspace Rules Discovery** — auto-load `AGENTS.md` / `.artoo/rules.md` into the Workspace Context layer in `Plan` & `Build` modes (with explicit token count and toggle).
- **Sub-Agents / Parallel Plan Tasks** — delegate focused read-only research or test runs with isolated context windows that return compact summaries to the parent thread.
- **Image & Vision Input** — attach images/screenshots for vision-capable OpenAI-compatible models, stored as `artifacts` blobs.
- **Optional Voice I/O** — push-to-talk local STT (e.g., Whisper) driving `listening` equalizer mode and TTS driving `speaking` mouth cadence.
- **Release Packaging** — Linux `.AppImage` / `.deb` build scripts + automated release builds with stripped `libartoo_ffi.so` (`--release`).

---

## Phase 4 — Cross-Platform & Companion Mode

- **Android Port** — see [ANDROID_PORT.md](ANDROID_PORT.md) for the full compatibility matrix, responsive mobile layout plan, `cargo-ndk` build hook, and `cfg(target_os)` gating checklist.
- **Windows & macOS Desktop Builds** — update CMake/Xcode build hooks for `libartoo_ffi` (`.dll` / `.dylib`) and test keyring/shell tool portability.
- **Optional Mobile Companion (Android / iOS)** — connect to a desktop Artoo host over LAN or use direct OpenAI-compatible endpoints (sharing `artoo_core` and the Flutter theme/face widgets).
- **Optional Sync / Backup** — encrypted export/sync of SQLite snapshots across machines.
- **Shared `imagegen_theme` Package** — optionally extract `app_themes.dart` once both `imageGEN` and `Artoo` stabilize to share updates cleanly.
