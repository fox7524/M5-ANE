#!/bin/bash
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

echo "[*] Compiling test_parity_bridge.mm..."
clang++ -O3 -std=c++20 -fobjc-arc -DACCELERATE_NEW_LAPACK \
    -framework Metal \
    -framework MetalPerformanceShaders \
    -framework Accelerate \
    -framework Foundation \
    -framework IOSurface \
    -F/System/Library/PrivateFrameworks \
    -framework AppleNeuralEngine \
    "tests/test_parity_bridge.mm" \
    -o "tests/test_parity_bridge"

echo "[+] Compilation successful: tests/test_parity_bridge"
echo "[*] Running parity verification test..."
./tests/test_parity_bridge
