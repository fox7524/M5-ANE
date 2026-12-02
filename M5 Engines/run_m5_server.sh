#!/bin/zsh
# ==============================================================================
# ⚡️ M5 HETERO-LLM SERVER LAUNCHER (run_m5_server.sh)
# ==============================================================================
# Launches native llama-server with Metal GPU + Apple Neural Engine coordination
# ==============================================================================

DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="$DIR/build/m5-llama-server"
if [ ! -f "$BIN" ]; then
    BIN="$DIR/../OLD/unusable/llama.cpp/build/bin/llama-server"
fi

MODEL="${1:-/Users/fox/.llm/LLModels/HauhauCS/Nemotron 3.5 Bolt E4B/Nemotron-3.5-Bolt-E4B-Q4_K_M.gguf}"
PORT="${2:-8080}"
CTX="${3:-4096}"

if [ ! -f "$MODEL" ]; then
    echo "[-] Model not found at: $MODEL"
    echo "Usage: ./run_m5_server.sh <path_to_gguf_model> [port] [context_size]"
    exit 1
fi

echo "=========================================================="
echo "⚡️ STARTING M5 PRO HETERO-LLM SERVER"
echo "=========================================================="
echo "[*] Model:        $MODEL"
echo "[*] Listening on: http://127.0.0.1:$PORT"
echo "[*] Context Size: $CTX"
echo "[*] Acceleration: Apple M5 Pro Metal GPU + Neural Engine (ANE)"
echo "=========================================================="

exec "$BIN" \
    -m "$MODEL" \
    --host 127.0.0.1 \
    --port "$PORT" \
    -c "$CTX" \
    -ngl 99 \
    --parallel 1
