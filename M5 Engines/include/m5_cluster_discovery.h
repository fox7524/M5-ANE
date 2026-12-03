// ==============================================================================
// ⚡️ M5 CLUSTER AUTO-DISCOVERY ENGINE (m5_cluster_discovery.h)
// ==============================================================================
// Zero-configuration Apple Bonjour (mDNS) peer discovery across Macs.
// Automatically discovers local Macs over Thunderbolt 4/5 and high-speed LAN.
// ==============================================================================

#ifndef M5_CLUSTER_DISCOVERY_H
#define M5_CLUSTER_DISCOVERY_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    char name[128];
    char ip[64];
    uint16_t port;
    char soc_name[128];
    uint32_t total_ram_gb;
    uint32_t free_ram_gb;
    double bandwidth_gbps;
    bool is_thunderbolt;
} m5_peer_node_t;

// Start advertising local Mac and browsing for peer Macs
int  m5_cluster_discovery_start(uint16_t port, const char* soc_name, uint32_t ram_gb);
void m5_cluster_discovery_stop(void);
int  m5_cluster_discovery_get_peer_count(void);
int  m5_cluster_discovery_get_peer(int index, m5_peer_node_t* out_peer);

#ifdef __cplusplus
}
#endif

#endif // M5_CLUSTER_DISCOVERY_H
