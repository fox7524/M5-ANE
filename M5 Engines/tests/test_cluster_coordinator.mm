// ==============================================================================
// ⚡️ M5 CLUSTER COORDINATOR TEST (test_cluster_coordinator.mm)
// ==============================================================================
// Verifies 5 Multi-Mac Cluster Architectures (TP, PP, RAM, MoE, Speculative).
// ==============================================================================

#import "m5_cluster_coordinator.h"
#import <Foundation/Foundation.h>
#include <iostream>
#include <cassert>
#include <string>

using namespace m5;

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================\n";
        std::cout << "⚡️ M5 HETEROGENEOUS CLUSTER COORDINATOR VERIFICATION\n";
        std::cout << "Target: Multi-Mac Distributed Inference (5 Cluster Modes)\n";
        std::cout << "====================================================================\n";

        auto& coord = ClusterCoordinator::instance();

        // 1. Verify Local Node Registration
        const auto& nodes = coord.get_nodes();
        assert(!nodes.empty() && "Local node was not registered!");
        std::cout << "[PASS] Local node detected: " << nodes[0].hostname 
                  << " (" << nodes[0].soc_name << ", " << nodes[0].total_ram_gb << " GB RAM)\n";
        std::cout << "[PASS] Detected IP: " << nodes[0].ip_address << "\n";

        // 2. Add Secondary Node (e.g. M3 Max 36GB)
        ClusterNode remote;
        remote.node_id = "node-macbook-m3";
        remote.hostname = "MacBook-Pro-M3Max.local";
        remote.ip_address = "192.168.2.15";
        remote.port = 50052;
        remote.soc_name = "Apple M3 Max (30-Core GPU)";
        remote.total_ram_gb = 36;
        remote.free_ram_gb = 28;
        remote.link_bandwidth_gbps = 40.0; // Thunderbolt 4
        remote.is_primary = false;
        remote.is_active = true;
        coord.add_remote_node(remote);

        assert(coord.get_nodes().size() == 2 && "Remote node failed to register!");
        std::cout << "[PASS] Registered secondary node: " << remote.hostname << " via Thunderbolt (40 Gbps)\n";

        // 3. Test Mode 0: Tensor-Parallel (TP)
        auto plan_tp = coord.compute_cluster_plan(ClusterMode::TENSOR_PARALLEL, ClusterEngine::LLAMA_CPP, "Qwen2.5-72B-Q4.gguf", 80);
        assert(plan_tp.is_valid && "TP plan invalid!");
        assert(plan_tp.primary_launch_command.find("--tensor-split") != std::string::npos && "TP must emit --tensor-split!");
        std::cout << "[PASS] Mode 1 (Tensor-Parallel): " << plan_tp.status_message << "\n";
        std::cout << "       Primary:   " << plan_tp.primary_launch_command << "\n";
        std::cout << "       Secondary: " << plan_tp.secondary_launch_command << "\n\n";

        // 4. Test Mode 1: Layer-Pipeline (PP)
        auto plan_pp = coord.compute_cluster_plan(ClusterMode::LAYER_PIPELINE, ClusterEngine::LLAMA_CPP, "Llama-3.3-70B.gguf", 80);
        assert(plan_pp.is_valid && "PP plan invalid!");
        assert(plan_pp.layer_ranges.size() == 2 && "PP must define 2 layer ranges!");
        std::cout << "[PASS] Mode 2 (Layer-Pipeline): " << plan_pp.status_message << "\n";
        std::cout << "       Primary:   " << plan_pp.primary_launch_command << "\n";
        std::cout << "       Secondary: " << plan_pp.secondary_launch_command << "\n\n";

        // 5. Test Mode 2: RAM Pool Expansion
        auto plan_ram = coord.compute_cluster_plan(ClusterMode::RAM_POOL, ClusterEngine::LLAMA_CPP, "DeepSeek-V3-Q4.gguf", 60);
        assert(plan_ram.is_valid && "RAM pool plan invalid!");
        assert(plan_ram.primary_launch_command.find("--kv-unified") != std::string::npos && "RAM plan must enable --kv-unified!");
        std::cout << "[PASS] Mode 3 (Unified RAM Pool): " << plan_ram.status_message << "\n";
        std::cout << "       Primary:   " << plan_ram.primary_launch_command << "\n";
        std::cout << "       Secondary: " << plan_ram.secondary_launch_command << "\n\n";

        // 6. Test Mode 3: MoE Expert Routing
        auto plan_moe = coord.compute_cluster_plan(ClusterMode::MOE_EXPERT, ClusterEngine::LLAMA_CPP, "Mixtral-8x7B.gguf", 32);
        assert(plan_moe.is_valid && "MoE plan invalid!");
        assert(plan_moe.primary_launch_command.find("--expert-split") != std::string::npos && "MoE plan must enable --expert-split!");
        std::cout << "[PASS] Mode 4 (MoE Expert Routing): " << plan_moe.status_message << "\n";
        std::cout << "       Primary:   " << plan_moe.primary_launch_command << "\n";
        std::cout << "       Secondary: " << plan_moe.secondary_launch_command << "\n\n";

        // 7. Test Mode 4: Speculative Distributed Cluster
        auto plan_spec = coord.compute_cluster_plan(ClusterMode::SPECULATIVE_CLUSTER, ClusterEngine::LLAMA_CPP, "Nemotron-3.5-Bolt.gguf", 32);
        assert(plan_spec.is_valid && "Speculative cluster plan invalid!");
        assert(plan_spec.primary_launch_command.find("--draft-remote") != std::string::npos && "Spec plan must enable --draft-remote!");
        std::cout << "[PASS] Mode 5 (Speculative Cluster): " << plan_spec.status_message << "\n";
        std::cout << "       Primary:   " << plan_spec.primary_launch_command << "\n";
        std::cout << "       Secondary: " << plan_spec.secondary_launch_command << "\n\n";

        // 8. Test C-ABI Bridge (used by Swift)
        assert(m5_cluster_get_mode_count() == 5 && "C-ABI must report 5 modes!");
        m5_cluster_mode_info_t info;
        m5_cluster_get_mode_info(1, &info);
        assert(info.mode_name != nullptr && "Mode name must not be null!");
        std::cout << "[PASS] C-ABI Swift Bridge: Mode 1 = " << info.mode_name << " (" << info.mode_tag << ")\n";

        char p_cmd[512] = {0}, s_cmd[512] = {0};
        int rc = m5_cluster_generate_plan(0, 0, "test.gguf", 32, p_cmd, sizeof(p_cmd), s_cmd, sizeof(s_cmd));
        assert(rc == 0 && "C-ABI plan generation failed!");
        assert(strlen(p_cmd) > 0 && "C-ABI primary command is empty!");
        std::cout << "[PASS] C-ABI Plan Generation verified: " << p_cmd << "\n";

        std::cout << "--------------------------------------------------------------------\n";
        std::cout << "🚀 [CLUSTER COORDINATOR] SUCCESS: All 5 Multi-Mac modes validated!\n";
        std::cout << "====================================================================\n";
    }
    return 0;
}
