// ==============================================================================
// ⚡️ ANE LINEAR KERNEL (ane_linear_kernel.h)
// ==============================================================================
// Reusable, standalone Apple Neural Engine (ANE) linear-projection kernel.
//
// Purpose (Expectations.md #20):
//   The numerical result proven by tests/test_parity_bridge.mm is extracted here
//   into a single, independently testable module. NO pipeline may mount this
//   module until tests/test_ane_linear_kernel passes on its own.
//
// Math (identical to the verified parity bridge):
//   y[M, N] = x[M, K] * W[N, K]^T      (row-major, FP16 in / FP16 out)
//   Lowered to a 1x1 convolution on ANE with planar 4D NCHW [1, C, 1, S] I/O,
//   where C = feature channel, S = token (spatial) axis.
//
// Guarantees:
//   * Zero-copy IOSurface I/O, 64-byte row-stride aligned (Expectations #12).
//   * Fixed 64-byte/128-byte ANE container geometry (hardware protocol, not a tunable).
//   * Every failure path returns an error code => caller falls back to GPU
//     (Expectations #13). No silent garbage.
//   * Successful evaluates are counted (Expectations #10/#18: counter > 0 is the
//     bare-minimum proof that ANE actually evaluated; parity is the second gate).
//
// This module is intentionally GPU-agnostic: it owns ANE only. Token splitting,
// scheduling and GPU dispatch live in the caller (ggml backend / interceptor).
// ==============================================================================

#ifndef ANE_LINEAR_KERNEL_H
#define ANE_LINEAR_KERNEL_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// Opaque kernel handle.
typedef struct ANELinearKernel ANELinearKernel;

// Compile an in-memory ANE linear kernel for a FIXED token extent.
//
//   K          : input feature dimension (hidden size)          -> MIL channels-in
//   N          : output feature dimension                        -> MIL channels-out
//   max_tokens : compiled spatial extent S; the largest token batch this kernel
//                can evaluate. Calls to eval() with fewer tokens are zero-padded.
//   w_fp16     : weights, row-major [N * K] FP16. Internally packed into the
//                ANE weight container (build_ane_weight_blob).
//
// Returns a handle on success, or NULL on any failure (caller MUST fall back to
// GPU). Inspect ane_linear_kernel_last_error() for the reason.
ANELinearKernel *ane_linear_kernel_compile(int K, int N, int max_tokens,
                                           const uint16_t *w_fp16);

// Evaluate a token batch on ANE.
//
//   x_fp16 : input activations, row-major [tokens * K] FP16 (caller-owned)
//   y_fp16 : output activations, row-major [tokens * N] FP16 (caller-owned,
//            preallocated). Landing zone for the zero-copy surface read-back.
//   tokens : number of tokens to evaluate, 1 <= tokens <= max_tokens.
//
// Returns 0 on success, negative on failure (caller MUST fall back to GPU).
// On success the internal eval counter is incremented exactly once.
int ane_linear_kernel_eval(ANELinearKernel *k, const uint16_t *x_fp16,
                           uint16_t *y_fp16, int tokens);

// Release the kernel, its ANE model, its IOSurfaces and its temp files.
// Safe to call with NULL. Expectations #19: no leaked IOSurfaces / dirs.
void ane_linear_kernel_free(ANELinearKernel *k);

// Telemetry (Expectations #10/#18): successful ANE evaluates since process start.
// A value > 0 is the minimum evidence that ANE actually evaluated (parity is the
// second gate). This is process-wide, matching the shared-memory telemetry model.
uint64_t ane_linear_kernel_eval_count(void);

// Human-readable description of the most recent failure (for reporting,
// Expectations #11/#13). Never NULL; empty string if no error yet.
const char *ane_linear_kernel_last_error(void);

#ifdef __cplusplus
}
#endif

#endif // ANE_LINEAR_KERNEL_H
