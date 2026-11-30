// ==============================================================================
// ⚡️ M5 MULTI-DIE & NUMA TOPOLOGY ABSTRACTION (m5_device_node.h)
// ==============================================================================
// Ready for Apple M5 Ultra (UltraFusion interconnect: Die 0 + Die 1).
// Pins heterogeneous workloads locally to avoid cross-die memory latency.
// ==============================================================================

#pragma once

#include <vector>
#include <string>
#include <cstdint>
#include <cstddef>

namespace m5 {

enum class DieAffinity {
    DIE_0 = 0,
    DIE_1 = 1,
    UNIFIED_CROSS_DIE = 2
};

struct DeviceNode {
    uint32_t die_id;
    std::string name;
    size_t memory_bandwidth_gbps;
    bool has_active_ane;
    bool has_active_gpu;
    size_t sram_capacity_mb;
};

class M5Topology {
public:
    static M5Topology& instance();

    // Queries Apple Silicon device tree for UltraFusion multi-die configuration
    void probe_system_topology();

    size_t get_node_count() const;
    const DeviceNode& get_node(size_t index) const;

    // NUMA-Aware layer routing:
    // Even layers -> Die 0 (GPU_0 + ANE_0)
    // Odd layers  -> Die 1 (GPU_1 + ANE_1 on M5 Ultra)
    uint32_t get_target_die_for_layer(size_t layer_index) const;

    bool is_m5_ultra() const;

private:
    M5Topology();
    std::vector<DeviceNode> m_nodes;
    bool m_is_multi_die;
};

} // namespace m5
