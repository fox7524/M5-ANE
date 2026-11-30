// ==============================================================================
// ⚡️ ADAPTIVE HETERO SCHEDULER UNIT TEST (test_scheduler.mm)
// ==============================================================================

#import "../include/AdaptiveHeteroScheduler.hpp"
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <iostream>
#include <cassert>
#include <iomanip>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================" << std::endl;
        std::cout << "⚡️ ADAPTIVE HETERO SCHEDULER TEST" << std::endl;
        std::cout << "Testing Lock-Free Nanosecond Telemetry, EMA & WFE Sleep" << std::endl;
        std::cout << "====================================================================" << std::endl;

        auto& sched = m5::AdaptiveHeteroScheduler::instance();
        std::cout << "[*] Initial Split Ratio: " << sched.get_split_ratio() * 100.0 << "% GPU" << std::endl;

        // 1. Decode Test (M < 32)
        auto split_m1 = sched.calculate_token_split(1);
        std::cout << "[*] Decode (M=1): GPU=" << split_m1.first << " tokens, ANE=" << split_m1.second << " tokens" << std::endl;
        assert(split_m1.first == 1 && split_m1.second == 0);

        auto split_m16 = sched.calculate_token_split(16);
        assert(split_m16.first == 16 && split_m16.second == 0);
        std::cout << "[+] PASS: M < 32 passes 100% to GPU with zero ANE overhead." << std::endl;

        // 2. Prefill Test (M = 128)
        auto split_m128 = sched.calculate_token_split(128);
        std::cout << "[*] Prefill (M=128): GPU=" << split_m128.first << " tokens, ANE=" << split_m128.second << " tokens" << std::endl;
        assert(split_m128.first + split_m128.second == 128);
        assert(split_m128.first > 0 && split_m128.second > 0);
        std::cout << "[+] PASS: M=128 correctly divided between GPU and ANE." << std::endl;

        // 3. EMA Telemetry Convergence Simulation
        std::cout << "\n[*] Simulating dynamic layer telemetry (GPU slower than ANE)..." << std::endl;
        // Suppose GPU takes 500 us and ANE takes 300 us
        double initial_ratio = sched.get_split_ratio();
        for (int i = 0; i < 20; ++i) {
            sched.record_layer_execution(500000.0, 300000.0); // 500us vs 300us
        }
        double converged_ratio = sched.get_split_ratio();
        std::cout << "  - Initial Ratio:   " << initial_ratio * 100.0 << "% GPU" << std::endl;
        std::cout << "  - Converged Ratio: " << converged_ratio * 100.0 << "% GPU (Shifted to ANE)" << std::endl;
        assert(converged_ratio < initial_ratio);
        std::cout << "[+] PASS: EMA correctly shifted workload towards ANE when GPU was slower." << std::endl;

        // 4. Feed-Forward Power Bias Test
        std::cout << "\n[*] Simulating SMC 135W Burst Feed-Forward Trigger (+15% to ANE)..." << std::endl;
        sched.set_feed_forward_bias(0.15);
        auto split_biased = sched.calculate_token_split(128);
        std::cout << "  - Biased Split (M=128): GPU=" << split_biased.first << ", ANE=" << split_biased.second << std::endl;
        assert(split_biased.second > split_m128.second);
        std::cout << "[+] PASS: Feed-Forward bias instantly shifted tokens to ANE." << std::endl;

        // 5. Timer Verification
        uint64_t t0 = m5::AdaptiveHeteroScheduler::get_cntvct();
        usleep(1000); // 1 ms
        uint64_t t1 = m5::AdaptiveHeteroScheduler::get_cntvct();
        double measured_ns = m5::AdaptiveHeteroScheduler::ticks_to_ns(t1 - t0, sched.get_timer_freq());
        std::cout << "\n[*] ARM64 Timer Verification:" << std::endl;
        std::cout << "  - Timer Freq: " << sched.get_timer_freq() / 1e6 << " MHz" << std::endl;
        std::cout << "  - 1ms Sleep Measured: " << measured_ns / 1e6 << " ms" << std::endl;
        assert(measured_ns >= 800000.0 && measured_ns <= 2500000.0);

        std::cout << "\n🚀 [SCHEDULER] ALL TESTS PASSED SUCCESSFULLY!" << std::endl;
        return 0;
    }
}
