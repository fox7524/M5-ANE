// ==============================================================================
// ⚡️ ADAPTIVE HETERO SCHEDULER (AdaptiveHeteroScheduler.hpp)
// ==============================================================================
// Lock-free, zero spin-lock, nanosecond-resolution C++20 scheduler.
// Synchronizes GPU and ANE token splitting using CNTVCT_EL0 and EMA.
// ==============================================================================

#pragma once

#include <cstdint>
#include <atomic>
#include <utility>
#include <algorithm>
#include <cmath>

#ifdef __OBJC__
#import <Metal/Metal.h>
#import <dispatch/dispatch.h>
#endif

namespace m5 {

class AdaptiveHeteroScheduler {
public:
    static AdaptiveHeteroScheduler& instance() {
        static AdaptiveHeteroScheduler s_instance;
        return s_instance;
    }

    // High-resolution ARM64 hardware timers
    static inline uint64_t get_cntvct() {
        uint64_t val;
        asm volatile("mrs %0, cntvct_el0" : "=r"(val));
        return val;
    }

    static inline uint64_t get_cntfrq() {
        uint64_t val;
        asm volatile("mrs %0, cntfrq_el0" : "=r"(val));
        return val;
    }

    static inline double ticks_to_ns(uint64_t delta_ticks, uint64_t freq) {
        return (double)delta_ticks * 1e9 / (double)freq;
    }

    AdaptiveHeteroScheduler()
        : m_split_ratio(0.68) // Default 68% GPU, 32% ANE
        , m_feed_forward_bias(0.0)
        , m_ema_gpu_ns(0.0)
        , m_ema_ane_ns(0.0)
        , m_alpha(0.25)
        , m_total_dispatches(0)
    {
        m_timer_freq = get_cntfrq();
        if (m_timer_freq == 0) m_timer_freq = 1000000000ULL; // Fallback 1GHz
    }

    // Calculate token split (GPU tokens, ANE tokens)
    std::pair<size_t, size_t> calculate_token_split(size_t total_tokens) const {
        if (total_tokens < 32) {
            // Decode / Small prompt: 100% GPU, 0% ANE
            return {total_tokens, 0};
        }

        double bias = m_feed_forward_bias.load(std::memory_order_relaxed);
        double base_ratio = m_split_ratio.load(std::memory_order_relaxed);
        double effective_gpu_ratio = std::clamp(base_ratio - bias, 0.20, 0.90);

        size_t gpu_tokens = static_cast<size_t>(std::round(total_tokens * effective_gpu_ratio));
        if (gpu_tokens >= total_tokens) gpu_tokens = total_tokens - 1;
        if (gpu_tokens < 1) gpu_tokens = 1;

        size_t ane_tokens = total_tokens - gpu_tokens;
        return {gpu_tokens, ane_tokens};
    }

    // Update telemetry from completed layer execution
    void record_layer_execution(double gpu_ns, double ane_ns) {
        m_total_dispatches.fetch_add(1, std::memory_order_relaxed);

        // Load existing EMA
        double cur_gpu_ema = m_ema_gpu_ns.load(std::memory_order_relaxed);
        double cur_ane_ema = m_ema_ane_ns.load(std::memory_order_relaxed);

        if (cur_gpu_ema <= 0.0) {
            cur_gpu_ema = gpu_ns;
            cur_ane_ema = ane_ns;
        } else {
            cur_gpu_ema = m_alpha * gpu_ns + (1.0 - m_alpha) * cur_gpu_ema;
            cur_ane_ema = m_alpha * ane_ns + (1.0 - m_alpha) * cur_ane_ema;
        }

        m_ema_gpu_ns.store(cur_gpu_ema, std::memory_order_relaxed);
        m_ema_ane_ns.store(cur_ane_ema, std::memory_order_relaxed);

        // Compute equilibrium adjustment
        // If GPU took longer, shift ratio towards ANE (decrease GPU ratio)
        // If ANE took longer, shift ratio towards GPU (increase GPU ratio)
        double diff = cur_gpu_ema - cur_ane_ema;
        double max_val = std::max(cur_gpu_ema, cur_ane_ema);
        if (max_val > 0.0) {
            double normalized_delta = diff / max_val; // in [-1.0, 1.0]
            double step = 0.03 * normalized_delta;   // 3% max adjustment per step

            double old_ratio = m_split_ratio.load(std::memory_order_relaxed);
            double new_ratio = std::clamp(old_ratio - step, 0.20, 0.90);
            m_split_ratio.store(new_ratio, std::memory_order_relaxed);
        }
    }

    // Feed-forward bias injected from SMC power observer
    void set_feed_forward_bias(double bias) {
        m_feed_forward_bias.store(std::clamp(bias, 0.0, 0.30), std::memory_order_relaxed);
    }

    double get_feed_forward_bias() const {
        return m_feed_forward_bias.load(std::memory_order_relaxed);
    }

    double get_split_ratio() const {
        return m_split_ratio.load(std::memory_order_relaxed);
    }

    double get_ema_gpu_ns() const {
        return m_ema_gpu_ns.load(std::memory_order_relaxed);
    }

    double get_ema_ane_ns() const {
        return m_ema_ane_ns.load(std::memory_order_relaxed);
    }

    uint64_t get_timer_freq() const {
        return m_timer_freq;
    }

    uint64_t get_total_dispatches() const {
        return m_total_dispatches.load(std::memory_order_relaxed);
    }

private:
    std::atomic<double> m_split_ratio;
    std::atomic<double> m_feed_forward_bias;
    std::atomic<double> m_ema_gpu_ns;
    std::atomic<double> m_ema_ane_ns;
    double m_alpha;
    uint64_t m_timer_freq;
    std::atomic<uint64_t> m_total_dispatches;
};

} // namespace m5
