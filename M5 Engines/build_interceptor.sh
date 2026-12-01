#!/bin/bash
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

echo "[*] Compiling m5_godmode_interceptor.dylib..."
clang++ -O3 -dynamiclib -std=c++20 -fobjc-arc \
    -I"include" \
    -framework Metal \
    -framework MetalPerformanceShaders \
    -framework Accelerate \
    -framework Foundation \
    -framework IOSurface \
    -F/System/Library/PrivateFrameworks \
    -framework AppleNeuralEngine \
    -framework IOKit \
    "m5_godmode_interceptor.mm" \
    "src/AdaptiveHeteroScheduler.mm" \
    "src/smc_power_observer.mm" \
    "src/m5_mlock.mm" \
    -o "m5_godmode_interceptor.dylib"

echo "[+] Successfully built: M5 Engines/m5_godmode_interceptor.dylib"

# Copy to release folders so llama.cpp and MLX have latest binary
if [ -d "release/llama.cpp-mac-arm64-apple-metal-advsimd-9.9.9-M5" ]; then
    cp -f "m5_godmode_interceptor.dylib" "release/llama.cpp-mac-arm64-apple-metal-advsimd-9.9.9-M5/"
    echo "[+] Synced to release llama.cpp backend"
fi

if [ -d "release/mlx-llm-mac-arm64-apple-metal-nax-advsimd-9.9.9-M5" ]; then
    cp -f "m5_godmode_interceptor.dylib" "release/mlx-llm-mac-arm64-apple-metal-nax-advsimd-9.9.9-M5/"
    echo "[+] Synced to release MLX backend"
fi
