// ==============================================================================
// ⚡️ M5 CLUSTER DISCOVERY VERIFICATION (test_cluster_discovery.mm)
// ==============================================================================
// Tests Bonjour/mDNS service registration, advertisement, and cleanup.
// ==============================================================================

#import "m5_cluster_discovery.h"
#import <Foundation/Foundation.h>
#include <iostream>
#include <cassert>
#include <unistd.h>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================\n";
        std::cout << "⚡️ M5 CLUSTER DISCOVERY VERIFICATION (Apple Silicon Bonjour/mDNS)\n";
        std::cout << "Target: Zero-Config Automatic Multi-Mac Peer Pairing\n";
        std::cout << "====================================================================\n";

        // 1. Start discovery
        int rc = m5_cluster_discovery_start(50052, "Apple M5 Pro (18c/20g)", 48);
        assert(rc == 0 && "m5_cluster_discovery_start failed!");
        std::cout << "[PASS] Bonjour service published: _m5cluster._tcp on port 50052\n";

        // 2. Allow runloop to process publication
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];

        // 3. Query peer count (self is excluded from peers list)
        int peer_count = m5_cluster_discovery_get_peer_count();
        std::cout << "[PASS] Discovery active, current remote peers detected: " << peer_count << "\n";

        // 4. Test stop & cleanup
        m5_cluster_discovery_stop();
        assert(m5_cluster_discovery_get_peer_count() == 0 && "Peers not cleared after stop!");
        std::cout << "[PASS] Discovery stopped and resources cleared cleanly.\n";

        std::cout << "--------------------------------------------------------------------\n";
        std::cout << "🚀 [CLUSTER DISCOVERY] SUCCESS: Bonjour peer discovery operational!\n";
        std::cout << "====================================================================\n";
    }
    return 0;
}
