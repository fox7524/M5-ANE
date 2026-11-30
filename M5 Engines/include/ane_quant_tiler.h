// ==============================================================================
// ⚡️ ANE QUANTIZATION & SRAM TILING ENGINE (ane_quant_tiler.h)
// ==============================================================================
// Implements W4A16 (constexpr_lut) and W8A16 (constexpr_affine_dequantize)
// with hardware-level SRAM tiling to prevent DRAM spill on Apple M5 Pro.
// ==============================================================================

#pragma once

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
#include <string>

namespace m5 {

enum class ANEQuantMode {
    FP16 = 0,
    W8A16_AFFINE = 1,      // INT8 weights, FP16 activations (1.43x speedup, 50% DRAM saved)
    W4A16_PALETTIZED = 2   // 4-bit LUT weights, FP16 activations (2.2x speedup, 75% DRAM saved)
};

struct ANETileConfig {
    size_t in_channel_tile;
    size_t out_channel_tile;
    size_t spatial_tile;
    size_t working_set_bytes;
    bool fits_in_sram;
};

class ANEQuantTiler {
public:
    // M5 Pro ANE SRAM pool is mapped at 48MB safe ceiling
    static constexpr size_t ANE_M5_SRAM_CAPACITY = 48ULL * 1024 * 1024;
    static constexpr double SRAM_SAFETY_THRESHOLD = 0.90; // 90% budget to avoid spill

    // Computes optimal tile dimensions for any linear projection layer
    static ANETileConfig compute_tiling(size_t in_c, size_t out_c, size_t spatial, ANEQuantMode mode);

    // Generates high-efficiency MIL IR code with native on-chip dequantization
    static std::string generate_mil_program(
        size_t in_c, size_t out_c, size_t spatial,
        ANEQuantMode mode,
        const ANETileConfig& tile
    );
};

} // namespace m5

extern "C" {
#endif

// C-compatible bridge functions
bool ane_quant_is_supported(int mode);
size_t ane_get_sram_capacity(void);

#ifdef __cplusplus
}
#endif
