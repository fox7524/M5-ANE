// ==============================================================================
// ⚡️ M5 MLX NATIVE ANE BRIDGE (m5_mlx_ane.h)
// ==============================================================================
// Native C-ABI interface for MLX Core (Apple Silicon Neural Engine Bridge).
// Replaces heavy FFN linear projections with zero-copy ANE execution.
// ==============================================================================

#pragma once

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Initializes ANE runtime and internal IOSurface caches
int m5_mlx_ane_init(void);

// Evaluates Linear Layer: Y = X * W^T on Apple Neural Engine
// in_fp16:      Input activation buffer [M, K] in FP16
// M:            Batch / Token count (e.g. 1 to 2048)
// K:            Input feature dimension (e.g. 4096)
// weight_fp16:  Weight buffer [N, K] in FP16
// N:            Output feature dimension (e.g. 11008 or 4096)
// out_fp16:     Destination buffer [M, N] in FP16
// Returns 0 on success, negative error code on failure
int m5_mlx_ane_linear_fp16(
    const uint16_t* in_fp16,
    size_t M,
    size_t K,
    const uint16_t* weight_fp16,
    size_t N,
    uint16_t* out_fp16
);

// Returns M5 Pro ANE telemetry (invocations, avg latency in microseconds)
void m5_mlx_ane_get_telemetry(uint64_t* out_eval_count, double* out_avg_us);

#ifdef __cplusplus
}
#endif
