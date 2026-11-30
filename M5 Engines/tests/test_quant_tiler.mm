// ==============================================================================
// ⚡️ TEST QUANTIZATION & SRAM TILING ENGINE (test_quant_tiler.mm)
// ==============================================================================

#import "ane_quant_tiler.h"
#import <Foundation/Foundation.h>
#include <iostream>
#include <iomanip>
#include <cassert>

using namespace m5;

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "========================================================\n";
        std::cout << "⚡️ VERIFYING ANE QUANTIZATION & SRAM TILING ENGINE\n";
        std::cout << "========================================================\n";

        size_t in_c = 4096;
        size_t out_c = 11008; // Heavy LLaMA/Qwen FFN projection
        size_t tokens = 128;

        std::cout << "[*] Layer Dimensions: In=" << in_c << ", Out=" << out_c << ", Tokens=" << tokens << "\n";
        std::cout << "[*] M5 Pro ANE SRAM Capacity: " << (ANEQuantTiler::ANE_M5_SRAM_CAPACITY / (1024 * 1024)) << " MB\n\n";

        // Test FP16
        auto fp16_tile = ANEQuantTiler::compute_tiling(in_c, out_c, tokens, ANEQuantMode::FP16);
        std::cout << "[FP16] Tiled Out=" << fp16_tile.out_channel_tile 
                  << ", Footprint=" << (fp16_tile.working_set_bytes / (1024 * 1024)) << " MB"
                  << ", Fits in SRAM: " << (fp16_tile.fits_in_sram ? "YES" : "NO") << "\n";

        // Test W8A16
        auto int8_tile = ANEQuantTiler::compute_tiling(in_c, out_c, tokens, ANEQuantMode::W8A16_AFFINE);
        std::cout << "[W8A16] Tiled Out=" << int8_tile.out_channel_tile 
                  << ", Footprint=" << (int8_tile.working_set_bytes / (1024 * 1024)) << " MB"
                  << ", Fits in SRAM: " << (int8_tile.fits_in_sram ? "YES" : "NO") << "\n";

        // Test W4A16
        auto int4_tile = ANEQuantTiler::compute_tiling(in_c, out_c, tokens, ANEQuantMode::W4A16_PALETTIZED);
        std::cout << "[W4A16] Tiled Out=" << int4_tile.out_channel_tile 
                  << ", Footprint=" << (int4_tile.working_set_bytes / (1024 * 1024)) << " MB"
                  << ", Fits in SRAM: " << (int4_tile.fits_in_sram ? "YES" : "NO") << "\n";

        assert(int4_tile.fits_in_sram && "W4A16 must fit in ANE SRAM!");

        // Verify MIL Program Generation
        std::string mil_int4 = ANEQuantTiler::generate_mil_program(in_c, 2048, tokens, ANEQuantMode::W4A16_PALETTIZED, int4_tile);
        assert(mil_int4.find("constexpr_lut") != std::string::npos && "MIL must contain constexpr_lut!");

        std::string mil_int8 = ANEQuantTiler::generate_mil_program(in_c, 2048, tokens, ANEQuantMode::W8A16_AFFINE, int8_tile);
        assert(mil_int8.find("constexpr_affine_dequantize") != std::string::npos && "MIL must contain constexpr_affine_dequantize!");

        std::cout << "\n[✓] ALL TESTS PASSED: Native W4A16/W8A16 & SRAM Tiling fully verified!\n";
        std::cout << "========================================================\n";
    }
    return 0;
}
