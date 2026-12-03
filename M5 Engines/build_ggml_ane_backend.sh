#!/bin/bash
# ==============================================================================
# Build the dynamically-loadable ggml ANE backend plugin + its verification test
# ==============================================================================
# Two artifacts:
#   1. build/libggml-ane.dylib     - the plugin, built exactly like llama.cpp's
#      other backends when GGML_BACKEND_DL is ON (MODULE + -DGGML_BACKEND_DL so
#      GGML_BACKEND_DL_IMPL emits the "ggml_backend_init" symbol the loader wants).
#   2. tests/test_ggml_ane_backend - a real ggml mul_mat graph, ANE vs CPU parity.
#
# The plugin links libggml-base (for ggml_backend_cpu_buffer_type / buft_is_host).
# The test links libggml (the aggregate: it carries ggml_backend_load) + base.
# ==============================================================================
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

LLAMA_DIR="${LLAMA_DIR:-/Users/fox/Documents/PROJECTS/M5/third_party/llama.cpp}"
GGML_INC="$LLAMA_DIR/ggml/include"   # public headers: ggml.h, ggml-backend.h
GGML_SRC="$LLAMA_DIR/ggml/src"       # private header: ggml-backend-impl.h
GGML_LIB="$LLAMA_DIR/build/bin"      # libggml.dylib / libggml-base.dylib

if [ ! -f "$GGML_LIB/libggml-base.dylib" ] || [ ! -f "$GGML_LIB/libggml.dylib" ]; then
    echo "[!] Missing ggml libraries in $GGML_LIB"
    echo "    Build them first:  cmake --build \"$LLAMA_DIR/build\" --target ggml"
    exit 1
fi

mkdir -p build

echo "[*] (1/2) Building plugin build/libggml-ane.dylib ..."
clang++ -O3 -std=c++20 -fobjc-arc \
    -DGGML_BACKEND_DL \
    -I"include" -I"$GGML_INC" -I"$GGML_SRC" \
    -bundle \
    "src/ggml-ane.mm" \
    "src/ane_linear_kernel.mm" \
    -framework Foundation \
    -framework IOSurface \
    -F/System/Library/PrivateFrameworks \
    -framework AppleNeuralEngine \
    -L"$GGML_LIB" -lggml-base \
    -Wl,-rpath,"$GGML_LIB" \
    -o "build/libggml-ane.dylib"
install_name_tool -change "@rpath/libggml-base.1.dylib" "@rpath/libggml-base.dylib" "build/libggml-ane.dylib" 2>/dev/null || true
codesign -f -s - "build/libggml-ane.dylib" 2>/dev/null || true
echo "[+] Built: build/libggml-ane.dylib"

echo "[*] (2/2) Building verification test tests/test_ggml_ane_backend ..."
clang++ -O3 -std=c++20 -fobjc-arc -DACCELERATE_NEW_LAPACK \
    -I"include" -I"$GGML_INC" \
    "tests/test_ggml_ane_backend.mm" \
    -framework Foundation \
    -framework Accelerate \
    -L"$GGML_LIB" -lggml -lggml-base \
    -Wl,-rpath,"$GGML_LIB" \
    -o "tests/test_ggml_ane_backend"
echo "[+] Built: tests/test_ggml_ane_backend"

echo "[*] Running integration verification (loads the plugin via ggml_backend_load)..."
./tests/test_ggml_ane_backend "$DIR/build/libggml-ane.dylib"
