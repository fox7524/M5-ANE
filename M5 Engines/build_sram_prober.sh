#!/bin/bash
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

echo "[*] Compiling tools/ane_sram_prober.mm..."
clang++ -O3 -std=c++20 -fobjc-arc \
    -framework Foundation \
    -framework IOSurface \
    -F/System/Library/PrivateFrameworks \
    -framework AppleNeuralEngine \
    "tools/ane_sram_prober.mm" \
    -o "tools/ane_sram_prober"

echo "[+] Compilation successful: tools/ane_sram_prober"
echo "[*] Running ANE SRAM & Quantization Probe..."
./tools/ane_sram_prober
