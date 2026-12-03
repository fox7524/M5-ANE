#!/bin/bash
# ==============================================================================
# ⚡️ M5 ULTIMATE OLLAMA RUNNER (run_ollama_m5.sh)
# ==============================================================================
# Launches Ollama with zero-overhead Apple M5 Pro Neural Engine (ANE) + Metal GPU.
# Zero binary modifications. Completely clean and safe.
# ==============================================================================

DIR="$(cd "$(dirname "$0")" && pwd)"
export GGML_BACKEND_PATH="$DIR/build:$GGML_BACKEND_PATH"
export M5_ANE_ENABLE=1

echo "======================================================================"
echo "⚡️ M5 PRO HETERO OLLAMA LAUNCHER"
echo "Target: Apple M5 Pro (18 CPU / 20 GPU / 16 ANE)"
echo "Plugin: $DIR/build/libggml-ane.dylib"
echo "======================================================================"

OLLAMA_BIN="$(which ollama 2>/dev/null || echo '/usr/local/bin/ollama')"

if [ ! -x "$OLLAMA_BIN" ]; then
    echo "[-] Ollama binary not found at $OLLAMA_BIN"
    exit 1
fi

exec "$OLLAMA_BIN" "$@"
