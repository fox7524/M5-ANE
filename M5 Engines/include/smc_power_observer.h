// ==============================================================================
// ⚡️ SMC POWER OBSERVER (smc_power_observer.h)
// ==============================================================================
// 10ms sampling of SoC, GPU, ANE, and DRAM power.
// Triggers feed-forward workload shift (15% to ANE) upon 135W burst detection.
// ==============================================================================

#pragma once

#include <cstdint>
#include <atomic>

namespace m5 {

struct PowerTelemetry {
    uint32_t cpu_power_mw;
    uint32_t gpu_power_mw;
    uint32_t ane_power_mw;
    uint32_t dram_power_mw;
    uint32_t total_pkg_power_mw;
    bool burst_active;
    double feed_forward_bias;
};

class SMCPowerObserver {
public:
    static SMCPowerObserver& instance() {
        static SMCPowerObserver s_instance;
        return s_instance;
    }

    SMCPowerObserver();
    ~SMCPowerObserver();

    void start();
    void stop();

    // Query latest snapshot
    PowerTelemetry get_telemetry() const;

    // Manual test injection (for unit tests / simulation)
    void inject_power_sample(uint32_t gpu_mw, uint32_t ane_mw, uint32_t total_mw);

private:
    void telemetry_thread_loop();
    void evaluate_power_state(uint32_t gpu_mw, uint32_t ane_mw, uint32_t total_mw);

    std::atomic<bool> m_running;
    std::atomic<uint32_t> m_cpu_mw;
    std::atomic<uint32_t> m_gpu_mw;
    std::atomic<uint32_t> m_ane_mw;
    std::atomic<uint32_t> m_dram_mw;
    std::atomic<uint32_t> m_total_pkg_mw;
    std::atomic<bool> m_burst_active;

    uint64_t m_burst_start_tick;
    uint32_t m_last_gpu_mw;
    int m_consecutive_gpu_drops;
};

} // namespace m5
