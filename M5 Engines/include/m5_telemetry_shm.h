// ==============================================================================
// ⚡️ M5 TELEMETRY SHARED MEMORY PROTOCOL (m5_telemetry_shm.h)
// ==============================================================================
// Ultra-low-overhead POSIX shared memory bridge between C++ LLM inference engine
// and M5 Ultimate SwiftUI Menubar App.
// ==============================================================================

#ifndef M5_TELEMETRY_SHM_H
#define M5_TELEMETRY_SHM_H

#include <stdint.h>
#include <stdbool.h>

#define M5_SHM_NAME "/tmp/m5_telemetry.dat"
#define M5_SHM_MAGIC 0x4D355445 // "M5TE"

#pragma pack(push, 8)
typedef struct {
    uint32_t magic;
    uint32_t version;
    double current_tps;         // Instantaneous tokens per second
    double current_ttft_ms;     // Time to first token in milliseconds
    uint64_t total_tokens;      // Lifetime tokens processed
    uint64_t last_eval_ticks;   // mach_absolute_time of last token
    uint32_t is_evaluating;     // 1 if currently decoding, 0 if idle
    uint32_t active_mode;       // 0: Split, 1: Speculative, 2: Pipeline, 3: Safe Hybrid
} m5_telemetry_shm_t;
#pragma pack(pop)

#endif // M5_TELEMETRY_SHM_H
