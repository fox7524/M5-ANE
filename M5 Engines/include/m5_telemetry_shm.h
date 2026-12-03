// ==============================================================================
// ⚡️ M5 TELEMETRY SHARED MEMORY PROTOCOL (m5_telemetry_shm.h)
// ==============================================================================
// Ultra-low-overhead POSIX shared memory bridge between C++ LLM inference engine
// and M5 Ultimate SwiftUI Menubar App.
// Zero-spin, lock-free memory mapped structure for real-time t/s & power HUD.
// ==============================================================================

#ifndef M5_TELEMETRY_SHM_H
#define M5_TELEMETRY_SHM_H

#include <stdint.h>
#include <stdbool.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <string.h>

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

#ifdef __cplusplus
extern "C" {
#endif

static inline m5_telemetry_shm_t* m5_telemetry_get_shm(bool create_if_needed) {
    static m5_telemetry_shm_t* s_shm = NULL;
    if (s_shm != NULL) {
        return s_shm;
    }

    int flags = create_if_needed ? (O_RDWR | O_CREAT) : O_RDWR;
    int fd = open(M5_SHM_NAME, flags, 0666);
    if (fd < 0) {
        return NULL;
    }

    struct stat st;
    if (fstat(fd, &st) != 0) {
        close(fd);
        return NULL;
    }

    size_t shm_size = sizeof(m5_telemetry_shm_t);
    if (st.st_size < (off_t)shm_size) {
        if (!create_if_needed) {
            close(fd);
            return NULL;
        }
        if (ftruncate(fd, shm_size) != 0) {
            close(fd);
            return NULL;
        }
    }

    void* addr = mmap(NULL, shm_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);

    if (addr == MAP_FAILED) {
        return NULL;
    }

    s_shm = (m5_telemetry_shm_t*)addr;
    if (create_if_needed && s_shm->magic != M5_SHM_MAGIC) {
        memset(s_shm, 0, shm_size);
        s_shm->magic = M5_SHM_MAGIC;
        s_shm->version = 1;
        s_shm->active_mode = 3; // Safe Hybrid
    }

    return s_shm;
}

static inline void m5_telemetry_record_tokens(uint64_t tokens, double latency_us, double ane_mb, double gpu_mb) {
    m5_telemetry_shm_t* shm = m5_telemetry_get_shm(true);
    if (!shm) return;

    if (latency_us > 0.0 && tokens > 0) {
        double tps = ((double)tokens / latency_us) * 1000000.0;
        // Exponential moving average for smooth HUD display
        if (shm->current_tps <= 0.0) {
            shm->current_tps = tps;
        } else {
            shm->current_tps = (shm->current_tps * 0.7) + (tps * 0.3);
        }
    }

    shm->total_tokens += tokens;
    shm->last_eval_ticks = mach_absolute_time();
    shm->is_evaluating = 1;

    // Write tensor traffic stats for GPU/ANE load gauge (/tmp/m5_tensor_stats)
    if (ane_mb > 0.0 || gpu_mb > 0.0) {
        static uint64_t s_last_stats_tick = 0;
        uint64_t now = mach_absolute_time();
        // Update at most once every ~50ms to minimize file I/O overhead
        if (now - s_last_stats_tick > 50000000) {
            s_last_stats_tick = now;
            FILE* f = fopen("/tmp/m5_tensor_stats", "w");
            if (f) {
                fprintf(f, "%.2f,%.2f\n", gpu_mb, ane_mb);
                fclose(f);
            }
        }
    }
}

static inline void m5_telemetry_set_idle(void) {
    m5_telemetry_shm_t* shm = m5_telemetry_get_shm(false);
    if (shm) {
        shm->is_evaluating = 0;
    }
}

#ifdef __cplusplus
}
#endif

#endif // M5_TELEMETRY_SHM_H
