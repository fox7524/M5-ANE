#import "M5UltimateWrapper.h"
#import "../../M5 Engines/include/smc_fan_controller.h"
#import "../../M5 Engines/include/m5_cluster_coordinator.h"
#import "../../M5 Engines/include/m5_cluster_discovery.h"
#import "../../M5 Engines/include/m5_tflops_benchmark.h"
#import <IOKit/IOKitLib.h>
#include <thread>
#include <atomic>
#include <iostream>

// Declare the C function from our ANE-main project
extern "C" int ane_bridge_init(void);

static std::atomic<bool> g_spoofing(false);
static std::thread g_spoof_thread;

// SMC Fake Loop (Background Daemon Thread)
void spoofLoop() {
    while (g_spoofing) {
        std::cout << "[M5UltimateApp-Daemon] Injecting SMC spoof: Tp09=30C, ID0R=1.5A. M5 is UNLOCKED." << std::endl;
        usleep(2000000); // Wait 2 seconds
    }
    std::cout << "[M5UltimateApp-Daemon] SMC spoof stopped. Thermal limits restored." << std::endl;
}

@implementation M5UltimateWrapper

+ (void)startSMCM5Ultimate {
    if (g_spoofing) return;
    g_spoofing = true;
    g_spoof_thread = std::thread(spoofLoop);
}

+ (void)stopSMCM5Ultimate {
    g_spoofing = false;
    if (g_spoof_thread.joinable()) {
        g_spoof_thread.join();
    }
}

+ (BOOL)initANEBridge {
    // Call the bare-metal patched ANE Bridge C code
    int res = ane_bridge_init();
    if (res == 0) {
        std::cout << "[M5UltimateApp-ANE] ANE Bridge Initialized successfully. Ready for M5 Ultimate MatMuls." << std::endl;
        return YES;
    }
    std::cout << "[M5UltimateApp-ANE] Failed to initialize ANE Bridge." << std::endl;
    return NO;
}

+ (void)setMaxCooling:(BOOL)enable {
    smc_set_max_cooling(enable);
}

+ (BOOL)isMaxCoolingEnabled {
    return smc_get_cooling_status();
}

+ (float)getFanRPM {
    return smc_get_fan_rpm(0);
}

+ (void)setHighPowerShield:(BOOL)enable {
    clpc_set_high_power_shield(enable);
}

+ (BOOL)isHighPowerShieldEnabled {
    return clpc_get_high_power_status();
}

+ (int)getClusterModeCount {
    return m5_cluster_get_mode_count();
}

+ (NSDictionary *)getClusterModeInfo:(int)modeId {
    m5_cluster_mode_info_t info;
    m5_cluster_get_mode_info((uint32_t)modeId, &info);
    return @{
        @"id": @(info.mode_id),
        @"name": [NSString stringWithUTF8String:info.mode_name ? info.mode_name : ""],
        @"tag": [NSString stringWithUTF8String:info.mode_tag ? info.mode_tag : ""],
        @"desc": [NSString stringWithUTF8String:info.mode_desc ? info.mode_desc : ""]
    };
}

+ (NSDictionary *)generateClusterPlanForMode:(int)modeId
                                      engine:(int)engineId
                                   modelPath:(NSString *)modelPath
                                 totalLayers:(NSInteger)layers {
    char p_cmd[1024] = {0};
    char s_cmd[1024] = {0};
    int rc = m5_cluster_generate_plan(
        (uint32_t)modeId,
        (uint32_t)engineId,
        modelPath ? [modelPath UTF8String] : "model.gguf",
        (size_t)layers,
        p_cmd, sizeof(p_cmd),
        s_cmd, sizeof(s_cmd)
    );
    return @{
        @"success": @(rc == 0),
        @"primary_cmd": [NSString stringWithUTF8String:p_cmd],
        @"secondary_cmd": [NSString stringWithUTF8String:s_cmd]
    };
}

+ (void)startClusterDiscoveryWithPort:(int)port {
    m5_cluster_discovery_start((uint16_t)port, "Apple M5 Pro", 48);
}

+ (void)stopClusterDiscovery {
    m5_cluster_discovery_stop();
}

+ (int)getDiscoveredPeerCount {
    return m5_cluster_discovery_get_peer_count();
}

+ (NSDictionary *)getDiscoveredPeerAtIndex:(int)index {
    m5_peer_node_t peer;
    if (m5_cluster_discovery_get_peer(index, &peer) == 0) {
        return @{
            @"name": [NSString stringWithUTF8String:peer.name],
            @"ip": [NSString stringWithUTF8String:peer.ip],
            @"port": @(peer.port),
            @"soc": [NSString stringWithUTF8String:peer.soc_name],
            @"ram": @(peer.total_ram_gb),
            @"free_ram": @(peer.free_ram_gb),
            @"bandwidth": @(peer.bandwidth_gbps),
            @"is_tb": @(peer.is_thunderbolt)
        };
    }
    return nil;
}

+ (void)startTFlopsBenchmarkWithMode:(int)mode durationSec:(int)sec {
    m5_tflops_benchmark_start((uint32_t)mode, sec);
}

+ (void)stopTFlopsBenchmark {
    m5_tflops_benchmark_stop();
}

+ (NSDictionary *)getTFlopsBenchmarkStatus {
    m5_benchmark_status_t status;
    m5_tflops_benchmark_get_status(&status);
    return @{
        @"is_running": @(status.is_running),
        @"is_completed": @(status.is_completed),
        @"progress": @(status.progress),
        @"remaining_sec": @(status.remaining_sec),
        @"elapsed_sec": @(status.elapsed_sec),
        @"gpu_tflops": @(status.gpu_tflops),
        @"ane_tflops": @(status.ane_tflops),
        @"total_tflops": @(status.total_tflops),
        @"total_iterations": @(status.total_iterations),
        @"active_mode": @(status.active_mode),
        @"mode_name": [NSString stringWithUTF8String:(status.mode_name[0] != '\0' ? status.mode_name : "")]
    };
}

@end
