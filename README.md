# Artoo

A local-first **Flutter + Rust** AI chat and coding-agent desktop app (Linux first), defaulting to the **Liquid Glass** theme and featuring an expressive native Flutter `CustomPainter` robot-head avatar adapted from [`fayazara/robot-heads`](https://github.com/fayazara/robot-heads).

Part of the free apps collection on **[hanudash.in](https://hanudash.in)**.

## Highlights

- **OpenAI-compatible providers** — Defaults to `openrouter/free` on OpenRouter (`https://openrouter.ai/api/v1`) and works with local servers (Ollama, llama.cpp, LM Studio, vLLM) or OpenAI.
- **Persistent SQLite FTS5 memory** — Full transcript search, context budgeting (`tiktoken-rs` + calibration), pinning, branching, and automatic/manual compaction.
- **Chat / Plan / Build modes** — Workspace tools with approval gates, granular permission rules, and optional MCP server support.
- **13 built-in themes** — Defaults to **Liquid Glass** (plus Glass Dark/Light, Geru Folk, Aurora, Neon Cyber, Neumorphic, Neobrutal, Clay, Sunset, and Minimal Dark).
- **Offline voice (optional)** — Falls back cleanly to system `spd-say` / `espeak-ng` if available, or install Supertonic 3 + TinyASR for neural English/Hindi TTS & mic input.
- **Expressive robot head** — Real-time animated avatar reacting to thinking, searching, listening, speaking, working, and errors.

## Getting Started

### Option 1: Prebuilt Releases (Linux & Android)
Download the latest Linux `.deb` / `.AppImage` or Android `.apk` (`arm64-v8a`) from the [GitHub Releases](https://github.com/arunlive28/Artoo/releases) page.

### Option 2: First-Time Free Model Setup (OpenRouter)
On first launch, Artoo defaults to **`openrouter/free`**. To chat with it:
1. Sign in at [openrouter.ai](https://openrouter.ai).
2. Create a free API key at [openrouter.ai/keys](https://openrouter.ai/keys).
3. Click the model button in the top-right bar and paste your key into **Provider Settings**.

*(Prefer fully offline? Click a one-click preset such as **Ollama** or **LM Studio** — no API key required.)*

### Option 3: Build From Source (Linux Desktop)

Requires **Rust** (`cargo`), **Flutter** (with Linux desktop enabled), and standard GTK/desktop build dependencies.

```bash
# Run Rust core tests
cd rust
cargo test -p artoo_core

# Analyze, test, and build the Flutter Linux app (auto-builds libartoo_ffi.so)
cd ../flutter
flutter pub get
flutter analyze
flutter test
flutter build linux --debug

# Launch
./build/linux/x64/debug/bundle/artoo
```

To build release `.deb` and `.AppImage` installers into `dist/`:

```bash
./scripts/package_linux.sh
```

### Option 4: Build Android APK (`arm64-v8a`)

Requires **Android SDK/NDK**, **Rust** (`aarch64-linux-android` target), **`cargo-ndk`**, and **Flutter**:

```bash
cd rust
cargo ndk -t arm64-v8a -o ../flutter/android/app/src/main/jniLibs build -p artoo_ffi --release

cd ../flutter
flutter build apk --release --target-platform android-arm64
```

## Voice Setup (Optional)

Read Aloud uses any detected local TTS engine (`Supertonic 3` → `Piper` → `spd-say` → `espeak-ng`) and automatically falls back if a previously selected engine isn't installed.

For high-quality offline English/Hindi neural TTS (**Supertonic 3**, Speaker 7) and microphone STT (**TinyASR**), run:

```bash
bash scripts/setup_voice_models.sh
```

Voice models are placed in `~/.local/share/artoo/voices` (or `<app folder>/voices` for portable setups).

## Project Layout

```text
Artoo/
├── assets/artoo.svg             # App icon
├── docs/                        # Phase 1 notes, roadmap, technical guide, Android port plan
├── scripts/
│   ├── package_linux.sh         # Builds .deb and .AppImage packages
│   └── setup_voice_models.sh    # Optional Supertonic 3 + TinyASR installer
├── skills/                      # Drop reusable .md skill guides here (empty by default)
├── rust/
│   ├── Cargo.toml
│   └── crates/
│       ├── artoo_core/          # Pure Rust agent engine
│       └── artoo_ffi/           # flutter_rust_bridge v2 facade -> libartoo_ffi.so
└── flutter/
    ├── flutter_rust_bridge.yaml
    ├── linux/CMakeLists.txt     # Builds & bundles libartoo_ffi.so into bundle/lib/
    ├── test/widget_test.dart
    └── lib/
        ├── main.dart
        ├── core/                # Backend interface, portable paths, file dialogs
        ├── themes/              # App palettes (defaults to Liquid Glass)
        ├── app/                 # Main shell, onboarding, shortcuts
        ├── src/rust/            # Generated frb v2 + freezed bindings
        └── features/            # Agents, chat, context, face, preview, projects, settings, tools, voice
```

## Documentation

- [Phase 1 Summary](docs/PHASE1.md)
- [Roadmap](docs/ROADMAP.md)
- [Technical Guide](docs/TECHNICAL_GUIDE.md)
- [Android Port Notes](docs/ANDROID_PORT.md)

## Links

- **Website:** [hanudash.in](https://hanudash.in)
- **Repository:** [github.com/arunlive28/Artoo](https://github.com/arunlive28/Artoo)

## License

MIT License — Copyright (c) 2027 [Hanudash.in](https://hanudash.in).
Includes MIT-licensed code adapted from [`fayazara/robot-heads`](https://github.com/fayazara/robot-heads), Copyright (c) 2026 Fayaz Ahmed.
