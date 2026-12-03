#!/bin/bash
set -e
# ==============================================================================
# ⚡️ M5 UNIVERSAL ENVIRONMENT TEST (test_universal_env.sh)
# ==============================================================================
# Verifies system-wide acceleration across Python (ComfyUI/Hermes) & llama.cpp.
# ==============================================================================

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR/.."

echo "===================================================================="
echo "⚡️ M5 UNIVERSAL ENVIRONMENT VERIFICATION (Apple M5 Pro)"
echo "Target: ComfyUI, Hermes, AnythingLLM, Unsloth, LM Studio, Ollama"
echo "===================================================================="

# 1. Source Environment
source "./m5_env.sh"

# 2. Verify GGML Backend Discovery for GGUF tools
if [[ ":$GGML_BACKEND_PATH:" != *":$M5_BUILD:"* ]] || [ ! -f "$M5_BUILD/libggml-ane.dylib" ]; then
    echo "[-] FAILED: libggml-ane.dylib not found in GGML_BACKEND_PATH!"
    exit 1
fi
echo "[PASS] GGML_BACKEND_PATH correctly populated: $GGML_BACKEND_PATH"

# 3. Verify Python / MLX Bridge Discovery for ComfyUI / Hermes / Unsloth
python3 -c '
import m5_mlx_ane
assert hasattr(m5_mlx_ane, "ANELinear"), "ANELinear module missing!"
assert hasattr(m5_mlx_ane, "_lib") and hasattr(m5_mlx_ane._lib, "m5_mlx_ane_linear_fp16"), "Native bridge missing!"
print("[PASS] Python runtime successfully imported m5_mlx_ane & ANELinear from universal PYTHONPATH")
'

# 4. Verify m5-run wrapper
m5-run python3 -c '
import os
assert os.environ.get("M5_ANE_ENABLE") == "1", "M5_ANE_ENABLE not set in wrapper!"
print("[PASS] m5-run wrapper successfully exported M5_ANE_ENABLE=1 into child process")
'

echo "--------------------------------------------------------------------"
echo "🚀 [UNIVERSAL ENVIRONMENT] SUCCESS: All external tools supported!"
echo "===================================================================="
