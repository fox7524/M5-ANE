// ==============================================================================
// ⚡️ M5 TELEMETRY SHARED MEMORY TEST (test_telemetry_shm.mm)
// ==============================================================================
// Verifies lock-free POSIX shared memory bridge for live MenuBar HUD.
// ==============================================================================

#import <Foundation/Foundation.h>
#include "m5_telemetry_shm.h"
#include <iostream>
#include <cassert>
#include <unistd.h>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================\n";
        std::cout << "⚡️ M5 TELEMETRY SHARED MEMORY VERIFICATION (Apple M5 Pro)\n";
        std::cout << "Target: In-memory lock-free HUD bridge between inference & Menubar\n";
        std::cout << "====================================================================\n";

        // 1. Get or create SHM
        m5_telemetry_shm_t* shm = m5_telemetry_get_shm(true);
        assert(shm != NULL && "Failed to map telemetry shared memory!");
        assert(shm->magic == M5_SHM_MAGIC && "Magic mismatch in shared memory!");
        std::cout << "[PASS] Shared memory initialized with magic: 0x" << std::hex << shm->magic << std::dec << "\n";

        uint64_t initial_tokens = shm->total_tokens;

        // 2. Record simulated tokens: 40 tokens evaluated in 1000 us (40,000 t/s burst)
        m5_telemetry_record_tokens(40, 1000.0, 12.5, 0.0);
        assert(shm->total_tokens == initial_tokens + 40 && "Token count did not increment!");
        assert(shm->is_evaluating == 1 && "is_evaluating state not set!");
        assert(shm->current_tps > 0.0 && "current_tps not updated!");
        std::cout << "[PASS] Token batch recorded: total=" << shm->total_tokens 
                  << ", smoothed tps=" << shm->current_tps << "\n";

        // 3. Verify /tmp/m5_tensor_stats written
        FILE* f = fopen("/tmp/m5_tensor_stats", "r");
        assert(f != NULL && "Failed to open /tmp/m5_tensor_stats!");
        float gpu_mb = 0.0f, ane_mb = 0.0f;
        int parsed = fscanf(f, "%f,%f", &gpu_mb, &ane_mb);
        fclose(f);
        assert(parsed == 2 && "Tensor stats file format invalid!");
        std::cout << "[PASS] /tmp/m5_tensor_stats valid: GPU=" << gpu_mb << " MB, ANE=" << ane_mb << " MB\n";

        // 4. Set idle
        m5_telemetry_set_idle();
        assert(shm->is_evaluating == 0 && "is_evaluating state not cleared!");
        std::cout << "[PASS] Idle state verified.\n";

        std::cout << "--------------------------------------------------------------------\n";
        std::cout << "🚀 [TELEMETRY SHM] SUCCESS: Shared memory bridge fully operational!\n";
        std::cout << "====================================================================\n";
    }
    return 0;
}
