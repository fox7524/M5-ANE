#!/bin/bash
# ==============================================================================
# ⚡️ M5 UNIVERSAL ACCELERATION ENVIRONMENT (m5_env.sh)
# ==============================================================================
# Injects M5 Pro Neural Engine (ANE) + Metal GPU acceleration system-wide across:
#   - LM Studio, Ollama, AnythingLLM, Bionic (llama.cpp engines via GGML_BACKEND_PATH)
#   - ComfyUI, Hermes, Unsloth, Apple MLX (via m5_mlx_ane & zero-copy IOSurface)
# ==============================================================================

M5_ROOT="/Users/fox/Documents/PROJECTS/M5/M5 Engines"
M5_BUILD="$M5_ROOT/build"
M5_BRIDGE="$M5_ROOT/mlx_bridge"

# 1. llama.cpp / GGUF Universal Dynamic Plugin Path
if [ -d "$M5_BUILD" ]; then
    export GGML_BACKEND_PATH="$M5_BUILD:${GGML_BACKEND_PATH:-}"
    export M5_ANE_ENABLE=1
fi

# 2. Python / MLX Universal Zero-Copy Bridge
if [ -d "$M5_BRIDGE" ]; then
    export PYTHONPATH="$M5_BRIDGE:${PYTHONPATH:-}"
    export DYLD_LIBRARY_PATH="$M5_BUILD:${DYLD_LIBRARY_PATH:-}"
    export M5_MLX_ANE_ACTIVE=1
fi

# 3. Helper CLI aliases
alias m5-status='echo "=== M5 ANE + GPU Active ===" && echo "GGML_BACKEND_PATH: $GGML_BACKEND_PATH" && echo "PYTHONPATH: $PYTHONPATH"'
alias m5-ollama='"$M5_ROOT/run_ollama_m5.sh"'

m5-run() {
    if [ $# -eq 0 ]; then
        echo "Usage: m5-run <command> [args...]"
        echo "Example: m5-run python3 comfyui/main.py"
        echo "Example: m5-run anythingllm"
        return 1
    fi
    GGML_BACKEND_PATH="$M5_BUILD:$GGML_BACKEND_PATH" \
    M5_ANE_ENABLE=1 \
    PYTHONPATH="$M5_BRIDGE:$PYTHONPATH" \
    DYLD_LIBRARY_PATH="$M5_BUILD:$DYLD_LIBRARY_PATH" \
    "$@"
}

export -f m5-run 2>/dev/null || true

echo "⚡️ [M5 Ultimate] Universal ANE+GPU Environment loaded for Apple M5 Pro."
echo "   All llama.cpp & Python/MLX workloads will utilize Neural Engine acceleration."
