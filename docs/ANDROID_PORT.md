# Artoo — Android Port Guide & Compatibility Assessment

This document captures what it takes to port **Artoo** (Flutter + Rust via `flutter_rust_bridge` v2) from Linux desktop to **Android** (`arm64-v8a` / `x86_64`).

## 1. Current Environment Status

Checked on this Linux machine:
- Installed Rust target: `x86_64-unknown-linux-gnu` only.
- Missing for Android builds:
  - Android SDK (`cmdline-tools`, `platform-tools`, API 34+ platform)
  - Android NDK (r26+ / r27+ recommended)
  - JDK 17 (`java` / `javac`)
  - Rust targets: `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android`
  - `cargo-ndk` (`cargo install cargo-ndk`)

## 2. Rust Crate Compatibility Matrix (`artoo_core` & `artoo_ffi`)

| Component | Android Status | Notes / Changes Required |
|---|---|---|
| `rusqlite` (`bundled`) | **Works** | Compiles SQLite C amalgamation directly via NDK Clang. Pass `android` app data dir (`getApplicationSupportDirectory()`) instead of `dirs::data_local_dir()` via `init_engine(data_dir: Option<String>)`. |
| `reqwest` (`rustls-tls`) | **Works** | Zero OpenSSL dependency; works natively on Android with `android.permission.INTERNET`. |
| `tiktoken-rs` | **Works** | Pure Rust BPE tokenizer. |
| `serde` / `tokio` / `uuid` / `chrono` | **Works** | Fully cross-platform. |
| `keyring` (`sync-secret-service`) | **Linux-only feature** | Gate behind `[target.'cfg(target_os = "linux")'.dependencies]` in `artoo_core/Cargo.toml`. On Android, use `flutter_secure_storage` (Android Keystore) via Dart and pass/cache the key, or store under `android-native-keyring-store`. |
| **MCP `http` transport** | **Works** | Standard HTTP/SSE JSON-RPC 2.0 over `reqwest`. |
| **MCP `stdio` transport** | **Unavailable / Restricted** | Android app sandboxes prevent spawning arbitrary CLIs like `npx`/`python`. Hide `stdio` option on `Platform.isAndroid` and default to `HTTP`. |
| **Workspace shell/file tools (`run_command`, `write_file`, `edit_file`)** | **Limited** | No desktop shell repo access. On Android, default to **Chat** mode (plus optional **Plan** / **Build** scoped to app-local storage or Storage Access Framework). |
| **Image attachments (Vision)** | **Works** | Stored as base64 in SQLite `artifacts`; `file_picker` supports Android gallery/camera picks. |
| **Sub-agents (`delegate_task`)** | **Works** | Pure HTTP/SQLite read-only loop (with `search_transcript` / `read_transcript_range`). |

## 3. Flutter UI Compatibility Checklist

| Area | Change Required |
|---|---|
| Responsive layout (`app_shell.dart`) | Desktop currently renders a 3-column `Row` (256px sidebar + chat + 272px inspector). Add a `LayoutBuilder` breakpoint (`< 900px`): move **Sessions & Search** into a left `Drawer`, move **RobotHead + Context Budget** into an `endDrawer` or bottom sheet, and compact the `_TopBar` (`Chat`/`Plan`/`Build` + profile icon + theme menu). |
| Keyboard composer shortcut | Enter-to-send stays for hardware keyboards; keep a clear Send button and `TextInputAction.newline` on touch devices. |
| `RobotHeadWidget` & Stress Buster | Pure Dart `CustomPainter` — works unchanged at 60/120 Hz on Android! Touch tap triggers hop & spin; double-tap opens full-screen Stress Buster. |
| `file_picker` v13 | Already supports Android SAF for JSON import/export and image attachment. |
| `flutter_rust_bridge` v2 | Works cleanly with `cargo-ndk` + Gradle `preBuild` hook copying `libartoo_ffi.so` into `flutter/android/app/src/main/jniLibs/<abi>/`. |
| Network cleartext | Local Ollama/LM Studio servers on LAN (`http://192.168.x.x:11434/v1`) require `android:usesCleartextTraffic="true"` (or a `network_security_config.xml`) in `AndroidManifest.xml`. |
| App data directory | Update `api::init_engine` to accept an optional `data_dir: Option<String>` from Dart (`path_provider`'s `getApplicationSupportDirectory().path`) because `dirs::data_local_dir()` returns `None` inside Android sandboxes. |

## 4. Recommended Implementation Order

1. **Install toolchain:**
   ```bash
   rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
   cargo install cargo-ndk
   ```
   Plus JDK 17 + Android Studio / SDK Command-line Tools + NDK r27.
2. **Gate Linux-only deps in `artoo_core/Cargo.toml`:**
   - Move `keyring = { ..., features = ["sync-secret-service", "crypto-rust"] }` under `[target.'cfg(target_os = "linux")'.dependencies]` and provide a no-op/stub fallback on Android (paired with `flutter_secure_storage` in Dart).
   - Add `#[cfg(not(target_os = "android"))]` guard around MCP `stdio` spawning (`mcp/mod.rs`).
3. **Pass explicit `data_dir` from Flutter:**
   - Add `path_provider` and pass `getApplicationSupportDirectory()` to `init_engine(dataDir: ...)` on Android/iOS.
4. **Scaffold Android runner & Gradle build:**
   ```bash
   cd Artoo/flutter
   flutter create --platforms=android .
   ```
   - Add `INTERNET` permission + cleartext LAN config to `AndroidManifest.xml`.
   - Build native libs with:
     ```bash
     cd Artoo/rust
     cargo ndk -t arm64-v8a -t x86_64 -o ../flutter/android/app/src/main/jniLibs build -p artoo_ffi --release
     ```
5. **Add responsive mobile layout (`< 900px` breakpoint) in `app_shell.dart`.**
6. **Build APK:**
   ```bash
   cd Artoo/flutter
   flutter build apk --release
   ```
