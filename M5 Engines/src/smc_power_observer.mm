// ==============================================================================
// ⚡️ SMC POWER OBSERVER IMPLEMENTATION (smc_power_observer.mm)
// ==============================================================================

#import "smc_power_observer.h"
#import "AdaptiveHeteroScheduler.hpp"
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#include <thread>
#include <chrono>
#include <iostream>

namespace m5 {

SMCPowerObserver::SMCPowerObserver()
    : m_running(false)
    , m_cpu_mw(15000)
    , m_gpu_mw(35000)
    , m_ane_mw(4000)
    , m_dram_mw(8000)
    , m_total_pkg_mw(62000)
    , m_burst_active(false)
    , m_burst_start_tick(0)
    , m_last_gpu_mw(0)
    , m_consecutive_gpu_drops(0)
{
}

SMCPowerObserver::~SMCPowerObserver() {
    stop();
}

void SMCPowerObserver::start() {
    if (m_running.exchange(true)) return;
    std::thread([this]() {
        this->telemetry_thread_loop();
    }).detach();
}

void SMCPowerObserver::stop() {
    m_running.store(false);
}

PowerTelemetry SMCPowerObserver::get_telemetry() const {
    PowerTelemetry t;
    t.cpu_power_mw = m_cpu_mw.load();
    t.gpu_power_mw = m_gpu_mw.load();
    t.ane_power_mw = m_ane_mw.load();
    t.dram_power_mw = m_dram_mw.load();
    t.total_pkg_power_mw = m_total_pkg_mw.load();
    t.burst_active = m_burst_active.load();
    t.feed_forward_bias = AdaptiveHeteroScheduler::instance().get_feed_forward_bias();
    return t;
}

void SMCPowerObserver::inject_power_sample(uint32_t gpu_mw, uint32_t ane_mw, uint32_t total_mw) {
    evaluate_power_state(gpu_mw, ane_mw, total_mw);
}

void SMCPowerObserver::evaluate_power_state(uint32_t gpu_mw, uint32_t ane_mw, uint32_t total_mw) {
    m_gpu_mw.store(gpu_mw);
    m_ane_mw.store(ane_mw);
    m_total_pkg_mw.store(total_mw);

    const uint32_t BURST_THRESHOLD_MW = 135000; // 135 Watts
    uint64_t now_tick = AdaptiveHeteroScheduler::get_cntvct();
    uint64_t freq = AdaptiveHeteroScheduler::instance().get_timer_freq();

    if (total_mw >= BURST_THRESHOLD_MW) {
        if (!m_burst_active.load()) {
            m_burst_active.store(true);
            m_burst_start_tick = now_tick;
            m_consecutive_gpu_drops = 0;
            m_last_gpu_mw = gpu_mw;
        } else {
            // Check burst duration
            double elapsed_ms = AdaptiveHeteroScheduler::ticks_to_ns(now_tick - m_burst_start_tick, freq) / 1e6;
            
            // Check GPU power drop (throttling detection)
            if (m_last_gpu_mw > 0 && gpu_mw < (m_last_gpu_mw * 0.90)) {
                m_consecutive_gpu_drops++;
            } else {
                m_consecutive_gpu_drops = 0;
            }
            m_last_gpu_mw = gpu_mw;

            // If 2.5s elapsed or GPU dropped power consecutively by 10%
            if (elapsed_ms >= 2500.0 || m_consecutive_gpu_drops >= 2) {
                // Apply 15% feed-forward bias to shift load to ANE
                AdaptiveHeteroScheduler::instance().set_feed_forward_bias(0.15);
            }
        }
    } else {
        if (m_burst_active.load()) {
            m_burst_active.store(false);
            m_consecutive_gpu_drops = 0;
            // Gradually decay bias back to 0.0
            double cur_bias = AdaptiveHeteroScheduler::instance().get_feed_forward_bias();
            if (cur_bias > 0.0) {
                AdaptiveHeteroScheduler::instance().set_feed_forward_bias(std::max(0.0, cur_bias - 0.05));
            }
        }
    }
}

void SMCPowerObserver::telemetry_thread_loop() {
    uint32_t loop_counter = 0;
    while (m_running.load()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
        loop_counter++;
        
        // Check for test override file or simulated power state
        FILE *f = fopen("/tmp/m5_power_override", "r");
        if (f) {
            uint32_t gpu = 0, ane = 0, total = 0;
            if (fscanf(f, "%u,%u,%u", &gpu, &ane, &total) == 3) {
                evaluate_power_state(gpu, ane, total);
            }
            fclose(f);
        }

        // Export live telemetry every 100ms for UI / MenuBar App
        if (loop_counter % 5 == 0) {
            FILE *out = fopen("/tmp/m5_power_telemetry", "w");
            if (out) {
                fprintf(out, "%.2f,%.2f,%.2f,%d\n",
                    (double)m_total_pkg_mw.load() / 1000.0,
                    (double)m_gpu_mw.load() / 1000.0,
                    (double)m_ane_mw.load() / 1000.0,
                    m_burst_active.load() ? 1 : 0);
                fclose(out);
            }
        }
    }
}

} // namespace m5
