#!/usr/bin/env bash
set -euo pipefail

RUNTIME_DIR="${PADKEY_VOICE_CLONE_HOME:-$HOME/Library/Application Support/PadKey/VoiceClone}"
UV_BIN="${UV_BIN:-/opt/homebrew/bin/uv}"
PYTHON_REQUEST="${PADKEY_VOICE_CLONE_PYTHON:-3.12}"

if [ ! -x "$UV_BIN" ]; then
  echo "uv is required at $UV_BIN. Install uv first." >&2
  exit 1
fi

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ffmpeg is required. Install it with: brew install ffmpeg" >&2
  exit 1
fi

mkdir -p "$RUNTIME_DIR/cache"
"$UV_BIN" venv "$RUNTIME_DIR/.venv" --python "$PYTHON_REQUEST" --clear
"$UV_BIN" pip install --python "$RUNTIME_DIR/.venv/bin/python" --upgrade pip wheel
"$UV_BIN" pip install --python "$RUNTIME_DIR/.venv/bin/python" "f5-tts-mlx"

"$RUNTIME_DIR/.venv/bin/python" - <<'PY'
import f5_tts_mlx.generate  # noqa: F401
import mlx.core as mx  # noqa: F401
print("PadKey local voice clone runtime is ready.")
PY

cat <<MSG

Installed PadKey voice clone runtime:
  $RUNTIME_DIR

Models are downloaded by F5-TTS-MLX on first preview and cached under:
  $RUNTIME_DIR/cache
MSG
