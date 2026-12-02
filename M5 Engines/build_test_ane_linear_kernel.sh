#!/bin/bash
# ==============================================================================
# Build & run the standalone ANE linear kernel module verification (Expectations #20)
# ==============================================================================
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

echo "[*] Building module src/ane_linear_kernel.mm + tests/test_ane_linear_kernel.mm..."
clang++ -O3 -std=c++20 -fobjc-arc -DACCELERATE_NEW_LAPACK \
    -I"include" \
    -framework Foundation \
    -framework IOSurface \
    -framework Accelerate \
    -F/System/Library/PrivateFrameworks \
    -framework AppleNeuralEngine \
    "src/ane_linear_kernel.mm" \
    "tests/test_ane_linear_kernel.mm" \
    -o "tests/test_ane_linear_kernel"

echo "[+] Compilation successful: tests/test_ane_linear_kernel"
echo "[*] Running standalone module verification..."
./tests/test_ane_linear_kernel
