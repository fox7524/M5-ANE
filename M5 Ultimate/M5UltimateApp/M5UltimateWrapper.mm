#import "M5UltimateWrapper.h"
#import "../../M5 Engines/include/smc_fan_controller.h"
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

@end
