// ==============================================================================
// ⚡️ TEST SPECULATIVE DRAFT ENGINE (test_speculative_engine.mm)
// ==============================================================================

#import "ane_speculative_engine.h"
#import <Foundation/Foundation.h>
#include <iostream>
#include <iomanip>
#include <cassert>

using namespace m5;

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "========================================================\n";
        std::cout << "⚡️ VERIFYING ANE SPECULATIVE DRAFT ENGINE\n";
        std::cout << "========================================================\n";

        ANESpeculativeEngine engine(4);
        std::cout << "[*] Speculative Window K: " << engine.get_draft_window() << " tokens\n";

        std::vector<int32_t> prompt = {101, 2054, 2003, 1037}; // "What is a..."
        
        // 1. Generate 4 candidate tokens from ANE Draft
        auto drafts = engine.draft_tokens_ane(prompt, 4);
        assert(drafts.size() == 4 && "Draft size must equal K=4");
        std::cout << "[+] ANE Draft Generated 4 Tokens: ";
        for (auto t : drafts) std::cout << t << " ";
        std::cout << "\n";

        // 2. Simulate Target Model predictions (3 matches + 1 divergence)
        std::vector<int32_t> target_predictions = drafts;
        target_predictions[3] = 9999; // 4th token differs

        auto result = engine.verify_and_accept(prompt, drafts, target_predictions);
        std::cout << "[+] Accepted Tokens from GPU Batch Verification: " << result.accepted_count << " / 4\n";
        std::cout << "[+] Acceptance Rate: " << std::fixed << std::setprecision(1) << (result.acceptance_rate * 100.0) << "%\n";
        std::cout << "[+] Effective Speedup: " << std::setprecision(2) << result.effective_speedup << "x\n";

        assert(result.accepted_count == 3);
        assert(result.effective_speedup > 2.0 && "Speedup must exceed 2.0x!");

        std::cout << "\n[✓] ALL TESTS PASSED: Speculative Draft Engine verified successfully!\n";
        std::cout << "========================================================\n";
    }
    return 0;
}
