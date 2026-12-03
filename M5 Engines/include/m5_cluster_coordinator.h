// ==============================================================================
// ⚡️ M5 HETEROGENEOUS CLUSTER COORDINATOR (m5_cluster_coordinator.h)
// ==============================================================================
// Multi-Mac distributed acceleration across Apple Silicon unified memory nodes.
// Supports 5 cluster architectures across llama.cpp, Apple MLX, and oMLX+:
//   1. Tensor-Level (TP): GEMM split over high-speed Thunderbolt (40-80 Gbps)
//   2. Layer-Level (PP): Sequential layer pipeline across nodes
//   3. RAM-Level: Disaggregated unified memory pool & KV-cache offload
//   4. MoE-Level (EP): Sparse expert routing across cluster nodes
//   5. Speculative Cluster: Distributed Draft (Node B) + Verify (Node A)
// ==============================================================================

#ifndef M5_CLUSTER_COORDINATOR_H
#define M5_CLUSTER_COORDINATOR_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
#include <string>
#include <vector>
#include <memory>

namespace m5 {

enum class ClusterMode : uint32_t {
    TENSOR_PARALLEL      = 0, // GEMM split across nodes (Megatron style)
    LAYER_PIPELINE       = 1, // Sequential layer partitions (activations only)
    RAM_POOL             = 2, // Unified memory expansion (remote KV-cache offload)
    MOE_EXPERT           = 3, // Expert routing across cluster nodes
    SPECULATIVE_CLUSTER  = 4  // Distributed Draft (Secondary) + Verify (Primary)
};

enum class ClusterEngine : uint32_t {
    LLAMA_CPP = 0,
    APPLE_MLX = 1,
    OMLX_PLUS = 2
};

struct ClusterNode {
    std::string node_id;
    std::string hostname;
    std::string ip_address;
    uint16_t    port;
    std::string soc_name;             // e.g. "Apple M5 Pro (18c/20g)"
    uint32_t    total_ram_gb;
    uint32_t    free_ram_gb;
    double      link_bandwidth_gbps;  // e.g. 80.0 for TB5, 40.0 for TB4, 10.0 for 10GbE
    bool        is_primary;
    bool        is_active;
};

struct ClusterPlan {
    ClusterMode   mode;
    ClusterEngine engine;
    std::string   model_name;
    size_t        total_layers;
    std::vector<std::pair<size_t, size_t>> layer_ranges; // [start, end] per node
    std::vector<double> split_ratios;                    // e.g. [0.60, 0.40]
    std::string   primary_launch_command;
    std::string   secondary_launch_command;
    bool          is_valid;
    std::string   status_message;
};

class ClusterCoordinator {
public:
    static ClusterCoordinator& instance();

    ClusterCoordinator();
    ~ClusterCoordinator() = default;

    // Node registry & discovery
    void register_local_node(const std::string& soc_name, uint32_t total_ram_gb, uint32_t free_ram_gb);
    void add_remote_node(const ClusterNode& node);
    void remove_node(const std::string& node_id);
    void clear_nodes();
    const std::vector<ClusterNode>& get_nodes() const;

    // Topology & partition computation
    ClusterPlan compute_cluster_plan(
        ClusterMode mode,
        ClusterEngine engine,
        const std::string& model_name,
        size_t total_layers
    );

    // Mode names & descriptions for UI
    static const char* get_mode_name(ClusterMode mode);
    static const char* get_mode_description(ClusterMode mode);
    static const char* get_mode_tag(ClusterMode mode);

private:
    std::vector<ClusterNode> m_nodes;
};

} // namespace m5
#endif // __cplusplus

// C-ABI exports for Swift & Objective-C bridging
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint32_t mode_id;
    const char* mode_name;
    const char* mode_tag;
    const char* mode_desc;
} m5_cluster_mode_info_t;

int  m5_cluster_init(void);
int  m5_cluster_get_mode_count(void);
void m5_cluster_get_mode_info(uint32_t mode_id, m5_cluster_mode_info_t* out_info);
int  m5_cluster_generate_plan(
    uint32_t mode_id,
    uint32_t engine_id,
    const char* model_path,
    size_t total_layers,
    char* out_primary_cmd,
    size_t primary_cmd_max_len,
    char* out_secondary_cmd,
    size_t secondary_cmd_max_len
);

#ifdef __cplusplus
}
#endif

#endif // M5_CLUSTER_COORDINATOR_H
