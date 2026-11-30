// ==============================================================================
// ⚡️ SMC POWER OBSERVER UNIT TEST (test_smc_observer.mm)
// ==============================================================================

#import "../include/smc_power_observer.h"
#import "../include/AdaptiveHeteroScheduler.hpp"
#import <Foundation/Foundation.h>
#include <iostream>
#include <cassert>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================" << std::endl;
        std::cout << "⚡️ SMC POWER OBSERVER UNIT TEST" << std::endl;
        std::cout << "Testing 135W Burst Detection & 15% ANE Feed-Forward Workload Shift" << std::endl;
        std::cout << "====================================================================" << std::endl;

        auto& obs = m5::SMCPowerObserver::instance();
        auto& sched = m5::AdaptiveHeteroScheduler::instance();
        sched.set_feed_forward_bias(0.0);

        // 1. Normal Load (70W total, well below 135W threshold)
        std::cout << "[*] Step 1: Normal system load (70W total, 45W GPU, 4W ANE)..." << std::endl;
        obs.inject_power_sample(45000, 4000, 70000);
        auto t1 = obs.get_telemetry();
        assert(!t1.burst_active);
        assert(t1.feed_forward_bias == 0.0);
        std::cout << "[+] PASS: Below 135W, burst is inactive and bias is 0.0." << std::endl;

        // 2. High Load Spike (145W total, triggering burst mode)
        std::cout << "\n[*] Step 2: Triggering burst window (145W total, 55W GPU)..." << std::endl;
        obs.inject_power_sample(55000, 4000, 145000);
        auto t2 = obs.get_telemetry();
        assert(t2.burst_active);
        std::cout << "[+] PASS: 145W successfully triggered burst_active flag." << std::endl;

        // 3. Simulating GPU power drop (throttling early indicator)
        std::cout << "\n[*] Step 3: Simulating GPU thermal throttling drops (>10% drop x 2)..." << std::endl;
        obs.inject_power_sample(48000, 4000, 140000); // Drop 1: 55000 -> 48000 (~12.7% drop)
        obs.inject_power_sample(42000, 4000, 138000); // Drop 2: 48000 -> 42000 (~12.5% drop)

        auto t3 = obs.get_telemetry();
        std::cout << "  - Feed-Forward Bias: " << t3.feed_forward_bias * 100.0 << "%" << std::endl;
        assert(t3.feed_forward_bias >= 0.15);
        std::cout << "[+] PASS: Consecutive GPU power drops immediately triggered 15% ANE feed-forward shift!" << std::endl;

        // Check scheduler token distribution
        auto split = sched.calculate_token_split(128);
        std::cout << "  - Adjusted Split (M=128): GPU=" << split.first << " tokens, ANE=" << split.second << " tokens" << std::endl;
        assert(split.second >= 60); // ANE got significantly increased token load!

        // 4. Recovery
        std::cout << "\n[*] Step 4: System power drops back to 60W (cooling down)..." << std::endl;
        obs.inject_power_sample(30000, 4000, 60000);
        auto t4 = obs.get_telemetry();
        assert(!t4.burst_active);
        std::cout << "  - Decayed Bias: " << t4.feed_forward_bias * 100.0 << "%" << std::endl;
        assert(t4.feed_forward_bias < 0.15);
        std::cout << "[+] PASS: Power drop deactivated burst and initiated bias decay." << std::endl;

        std::cout << "\n🚀 [SMC POWER OBSERVER] ALL TESTS PASSED SUCCESSFULLY!" << std::endl;
        return 0;
    }
}
