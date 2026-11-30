// ==============================================================================
// ⚡️ ANE SPECULATIVE DRAFT ENGINE (ane_speculative_engine.h)
// ==============================================================================
// High-Throughput Heterogeneous Speculative Decoding for Apple Silicon.
// ANE generates K candidate draft tokens (4W) -> GPU verifies in a single batch pass.
// ==============================================================================

#pragma once

#include <vector>
#include <cstdint>
#include <cstddef>

namespace m5 {

struct SpeculativeResult {
    std::vector<int32_t> accepted_tokens;
    size_t draft_count;
    size_t accepted_count;
    double acceptance_rate;
    double effective_speedup;
};

class ANESpeculativeEngine {
public:
    ANESpeculativeEngine(size_t draft_window_k = 4);
    ~ANESpeculativeEngine();

    // Configures the draft window size K (e.g. 4 or 5 tokens)
    void set_draft_window(size_t k);
    size_t get_draft_window() const;

    // Generates K candidate draft tokens using ANE resident draft model
    std::vector<int32_t> draft_tokens_ane(const std::vector<int32_t>& context, size_t k);

    // Executes parallel batch verification on GPU and determines accepted prefix
    SpeculativeResult verify_and_accept(
        const std::vector<int32_t>& context,
        const std::vector<int32_t>& draft_tokens,
        const std::vector<int32_t>& target_predictions
    );

    // Cumulative stats
    double get_cumulative_acceptance_rate() const;
    double get_cumulative_speedup() const;

private:
    size_t m_k;
    size_t m_total_drafted;
    size_t m_total_accepted;
};

} // namespace m5
