// ==============================================================================
// ⚡️ ANE QUANTIZATION & SRAM TILING ENGINE IMPLEMENTATION (ane_quant_tiler.mm)
// ==============================================================================
// Hardware-level SRAM tiling & native MIL constexpr quantization
// ==============================================================================

#import "ane_quant_tiler.h"
#import <Foundation/Foundation.h>
#include <sstream>
#include <algorithm>
#include <iostream>

namespace m5 {

ANETileConfig ANEQuantTiler::compute_tiling(size_t in_c, size_t out_c, size_t spatial, ANEQuantMode mode) {
    ANETileConfig cfg;
    double bytes_per_weight = 2.0;
    if (mode == ANEQuantMode::W8A16_AFFINE) bytes_per_weight = 1.0;
    else if (mode == ANEQuantMode::W4A16_PALETTIZED) bytes_per_weight = 0.5;

    size_t sram_budget = (size_t)(ANE_M5_SRAM_CAPACITY * SRAM_SAFETY_THRESHOLD);

    size_t in_tile = in_c;
    size_t out_tile = out_c;
    size_t s_tile = spatial;

    // Calculate memory footprint: Weights + Input Activation + Output Activation
    auto calc_footprint = [&](size_t ic, size_t oc, size_t s) -> size_t {
        size_t weight_bytes = (size_t)(ic * oc * bytes_per_weight);
        size_t act_in_bytes = ic * s * 2;   // FP16
        size_t act_out_bytes = oc * s * 2;  // FP16
        return weight_bytes + act_in_bytes + act_out_bytes;
    };

    size_t current_footprint = calc_footprint(in_tile, out_tile, s_tile);

    // If footprint exceeds SRAM, tile along out_channels first
    if (current_footprint > sram_budget) {
        size_t candidate_out_tile = 2048;
        while (candidate_out_tile >= 256 && calc_footprint(in_tile, candidate_out_tile, s_tile) > sram_budget) {
            candidate_out_tile /= 2;
        }
        out_tile = candidate_out_tile;
        current_footprint = calc_footprint(in_tile, out_tile, s_tile);
    }

    // If still exceeds, tile along in_channels
    if (current_footprint > sram_budget) {
        size_t candidate_in_tile = 2048;
        while (candidate_in_tile >= 256 && calc_footprint(candidate_in_tile, out_tile, s_tile) > sram_budget) {
            candidate_in_tile /= 2;
        }
        in_tile = candidate_in_tile;
        current_footprint = calc_footprint(in_tile, out_tile, s_tile);
    }

    cfg.in_channel_tile = in_tile;
    cfg.out_channel_tile = out_tile;
    cfg.spatial_tile = s_tile;
    cfg.working_set_bytes = current_footprint;
    cfg.fits_in_sram = (current_footprint <= sram_budget);

    return cfg;
}

std::string ANEQuantTiler::generate_mil_program(
    size_t in_c, size_t out_c, size_t spatial,
    ANEQuantMode mode,
    const ANETileConfig& tile
) {
    std::ostringstream ss;

    ss << "program(1.0)\n"
       << "[\n"
       << "  version: string = \"1.0.0\"\n"
       << "]\n"
       << "{\n"
       << "  func main(\n"
       << "    x: tensor<fp16, [1, " << in_c << ", 1, " << spatial << "]>\n"
       << "  ) -> (y: tensor<fp16, [1, " << out_c << ", 1, " << spatial << "]>)\n"
       << "  {\n";

    if (mode == ANEQuantMode::FP16) {
        ss << "    %w = const()[name = \"w\", val = tensor<fp16, [" 
           << out_c << ", " << in_c << ", 1, 1]> = file(\"weights_fp16.bin\")]\n";
    } else if (mode == ANEQuantMode::W8A16_AFFINE) {
        ss << "    %q_w = const()[name = \"q_w\", val = tensor<int8, [" 
           << out_c << ", " << in_c << ", 1, 1]> = file(\"weights_int8.bin\")]\n"
           << "    %scale = const()[name = \"scale\", val = tensor<fp16, [1]> = file(\"scale.bin\")]\n"
           << "    %bias = const()[name = \"bias\", val = tensor<fp16, [1]> = file(\"bias.bin\")]\n"
           << "    %w = constexpr_affine_dequantize(\n"
           << "      quantized_data = %q_w,\n"
           << "      scale = %scale,\n"
           << "      zero_point = %bias\n"
           << "    )\n";
    } else if (mode == ANEQuantMode::W4A16_PALETTIZED) {
        ss << "    %q_idx = const()[name = \"q_idx\", val = tensor<uint4, [" 
           << out_c << ", " << in_c << ", 1, 1]> = file(\"weights_lut4.bin\")]\n"
           << "    %lut = const()[name = \"lut\", val = tensor<fp16, [16]> = file(\"lut16.bin\")]\n"
           << "    %w = constexpr_lut(\n"
           << "      indices = %q_idx,\n"
           << "      lut = %lut\n"
           << "    )\n";
    }

    ss << "    %y = conv(\n"
       << "      x = x,\n"
       << "      weight = %w,\n"
       << "      strides = [1, 1],\n"
       << "      pad_type = \"valid\",\n"
       << "      pad = [0, 0, 0, 0],\n"
       << "      dilations = [1, 1],\n"
       << "      groups = 1\n"
       << "    )\n"
       << "  } -> (%y)\n"
       << "}\n";

    return ss.str();
}

} // namespace m5

extern "C" {

bool ane_quant_is_supported(int mode) {
    if (mode >= 0 && mode <= 2) return true;
    return false;
}

size_t ane_get_sram_capacity(void) {
    return m5::ANEQuantTiler::ANE_M5_SRAM_CAPACITY;
}

}
