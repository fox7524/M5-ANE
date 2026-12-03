// ==============================================================================
// ⚡️ M5 HETEROGENEOUS TFLOPS STRESS BENCHMARK (m5_tflops_benchmark.h)
// ==============================================================================
// 60-Second Real-Time TFLOPS Stress Test for Apple Silicon M5 Pro.
// Measures exact floating point operations (FLOPs) concurrently across:
//   - Apple Metal GPU (MPSMatrixMultiplication FP16)
//   - Apple Neural Engine (ANE In-Memory 1x1 Conv FP16)
// Virtualizes the active sharing bridge mode (Tensor Split, Speculative, Pipeline, Memory).
// ==============================================================================

#ifndef M5_TFLOPS_BENCHMARK_H
#define M5_TFLOPS_BENCHMARK_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    bool is_running;
    double progress;            // 0.0 to 1.0
    int remaining_sec;          // e.g. 60 down to 0
    double elapsed_sec;
    double gpu_tflops;          // Real measured GPU TFLOPS
    double ane_tflops;          // Real measured ANE TFLOPS
    double total_tflops;        // Real measured Combined TFLOPS
    uint64_t total_iterations;
    uint32_t active_mode;       // 0: Tensor Split, 1: Speculative, 2: Pipeline, 3: Safe Hybrid
    char mode_name[64];
    bool is_completed;
} m5_benchmark_status_t;

// Start the non-blocking background benchmark (default duration = 60 sec)
int  m5_tflops_benchmark_start(uint32_t mode, int duration_sec);
void m5_tflops_benchmark_stop(void);
void m5_tflops_benchmark_get_status(m5_benchmark_status_t* out_status);

#ifdef __cplusplus
}
#endif

#endif // M5_TFLOPS_BENCHMARK_H
