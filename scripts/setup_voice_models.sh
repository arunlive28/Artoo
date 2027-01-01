#!/usr/bin/env bash
set -euo pipefail

# Installs local offline voice engines for Artoo into ~/.local/share/artoo/voices:
#   1. sherpa-onnx offline TTS binary + Supertonic 3 int8 (Speaker 7 Hindi + multilingual!)
#   2. TinyASR (dkaraush/tinyasr) Rust CLI + English & Hindi INT4 packs (mic -> text)

VOICES_DIR="${HOME}/.local/share/artoo/voices"
mkdir -p "${VOICES_DIR}/sherpa-onnx" "${VOICES_DIR}/tinyasr/models"

echo "==> Target voices directory: ${VOICES_DIR}"

# 1. sherpa-onnx prebuilt Linux x64 binary
SHERPA_VER="1.13.8"
if [ ! -x "${VOICES_DIR}/sherpa-onnx/bin/sherpa-onnx-offline-tts" ]; then
  echo "==> Downloading sherpa-onnx v${SHERPA_VER} (linux-x64)..."
  TMP_TAR="$(mktemp /tmp/sherpa-onnx.XXXXXX.tar.bz2)"
  curl -fL "https://github.com/k2-fsa/sherpa-onnx/releases/download/v${SHERPA_VER}/sherpa-onnx-v${SHERPA_VER}-linux-x64-shared.tar.bz2" -o "${TMP_TAR}"
  tar -xjf "${TMP_TAR}" -C "${VOICES_DIR}/sherpa-onnx" --strip-components=1
  rm -f "${TMP_TAR}"
else
  echo "==> sherpa-onnx-offline-tts already installed."
fi

# 2. Supertonic 3 int8 model pack (includes Speaker 7!)
ST3_NAME="sherpa-onnx-supertonic-3-tts-int8-2026-05-11"
if [ ! -f "${VOICES_DIR}/supertonic-3/voice.bin" ]; then
  echo "==> Downloading Supertonic 3 int8 model..."
  TMP_ST3="$(mktemp /tmp/supertonic3.XXXXXX.tar.bz2)"
  curl -fL "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/${ST3_NAME}.tar.bz2" -o "${TMP_ST3}"
  mkdir -p "${VOICES_DIR}/supertonic-3"
  tar -xjf "${TMP_ST3}" -C "${VOICES_DIR}/supertonic-3" --strip-components=1
  rm -f "${TMP_ST3}"
else
  echo "==> Supertonic 3 model already installed."
fi

# 3. TinyASR Rust CLI (built locally with cargo)
if [ ! -x "${VOICES_DIR}/tinyasr/tinyasr" ]; then
  echo "==> Building TinyASR from github.com/dkaraush/tinyasr..."
  if [ ! -d "${VOICES_DIR}/tinyasr/src" ]; then
    git clone --depth 1 https://github.com/dkaraush/tinyasr.git "${VOICES_DIR}/tinyasr/src"
  fi
  (cd "${VOICES_DIR}/tinyasr/src" && cargo build --release)
  if [ -x "${VOICES_DIR}/tinyasr/src/target/release/tinyasr" ]; then
    cp -f "${VOICES_DIR}/tinyasr/src/target/release/tinyasr" "${VOICES_DIR}/tinyasr/tinyasr"
  fi
else
  echo "==> TinyASR binary already built."
fi

# 4. TinyASR English & Hindi model packs (from HuggingFace TelegramMessenger/TinyASR)
echo "==> TinyASR model download note:"
echo "    Browse/download your preferred packs from https://huggingface.co/TelegramMessenger/TinyASR/tree/main/models"
echo "    and place the .tzf.gz / .tzf files inside:"
echo "      ${VOICES_DIR}/tinyasr/models/"
echo "    (For example: the English pack and the Hindi/Marathi/Urdu pack.)"

echo ""
echo "Done! Restart Artoo and open Voice / Local TTS to test Supertonic 3 Speaker 7 + Droid FX + TinyASR."
