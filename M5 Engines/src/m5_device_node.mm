// ==============================================================================
// ⚡️ M5 MULTI-DIE & NUMA TOPOLOGY IMPLEMENTATION (m5_device_node.mm)
// ==============================================================================

#import "m5_device_node.h"
#import <Foundation/Foundation.h>
#include <sys/sysctl.h>
#include <iostream>

namespace m5 {

M5Topology& M5Topology::instance() {
    static M5Topology topo;
    return topo;
}

M5Topology::M5Topology() : m_is_multi_die(false) {
    probe_system_topology();
}

void M5Topology::probe_system_topology() {
    m_nodes.clear();

    // Query system model
    char model_buffer[256] = {0};
    size_t model_len = sizeof(model_buffer);
    sysctlbyname("hw.model", model_buffer, &model_len, NULL, 0);

    // Query CPU core count
    int ncpu = 0;
    size_t ncpu_len = sizeof(ncpu);
    sysctlbyname("hw.ncpu", &ncpu, &ncpu_len, NULL, 0);

    // On M5 Ultra, UltraFusion connects two dies (32+ CPU cores, 40+ GPU cores, 2 ANEs)
    if (ncpu >= 32) {
        m_is_multi_die = true;

        DeviceNode die0;
        die0.die_id = 0;
        die0.name = "Apple M5 Ultra - Die 0 (GPU_0 + ANE_0)";
        die0.memory_bandwidth_gbps = 400;
        die0.has_active_ane = true;
        die0.has_active_gpu = true;
        die0.sram_capacity_mb = 48;
        m_nodes.push_back(die0);

        DeviceNode die1;
        die1.die_id = 1;
        die1.name = "Apple M5 Ultra - Die 1 (GPU_1 + ANE_1)";
        die1.memory_bandwidth_gbps = 400;
        die1.has_active_ane = true;
        die1.has_active_gpu = true;
        die1.sram_capacity_mb = 48;
        m_nodes.push_back(die1);
    } else {
        // Standard M5 Pro / Max (Mono-Die)
        m_is_multi_die = false;

        DeviceNode die0;
        die0.die_id = 0;
        die0.name = "Apple M5 Pro - Mono Die (18 CPU / 20 GPU / 16 ANE)";
        die0.memory_bandwidth_gbps = 150;
        die0.has_active_ane = true;
        die0.has_active_gpu = true;
        die0.sram_capacity_mb = 48;
        m_nodes.push_back(die0);
    }
}

size_t M5Topology::get_node_count() const {
    return m_nodes.size();
}

const DeviceNode& M5Topology::get_node(size_t index) const {
    return m_nodes[index % m_nodes.size()];
}

uint32_t M5Topology::get_target_die_for_layer(size_t layer_index) const {
    if (!m_is_multi_die) return 0;
    // Interleave layers across dies to maximize local memory bandwidth
    return (uint32_t)(layer_index % 2);
}

bool M5Topology::is_m5_ultra() const {
    return m_is_multi_die;
}

} // namespace m5
