// ==============================================================================
// ⚡️ GGML ANE BACKEND HEADER (ggml-ane.h)
// ==============================================================================
// Native Apple Neural Engine (ANE) backend plugin for ggml / llama.cpp.
//
// This header is the single public surface of libggml-ane.dylib. It exposes:
//   * the backend registry entry point (for static registration), which is also
//     the target of GGML_BACKEND_DL_IMPL's ggml_backend_init(), and
//   * a cheap hardware reachability probe.
//
// Real ANE work happens in ggml_backend_i::graph_compute, which routes
// GGML_OP_MUL_MAT to the verified ANE linear kernel (include/ane_linear_kernel.h).
//
// Evaluation proof (Expectations.md #10) is deliberately NOT claimed by
// ggml_backend_is_ane_available(): a reachable framework is not proof. The
// process-wide evaluate counter is exported through the registry as the
// "ane_eval_count" proc address and must be > 0 before ANE is considered used.
// ==============================================================================

#pragma once

#include "ggml-backend.h"

#ifdef __cplusplus
extern "C" {
#endif

// Backend registry entry point. llama.cpp's dynamic loader calls this indirectly
// through ggml_backend_init() when it dlopen()s libggml-ane.dylib.
GGML_API ggml_backend_reg_t ggml_backend_ane_reg(void);

// Cheap hardware probe: resolves the private AppleNeuralEngine framework and the
// private classes the kernel needs. true means "reachable", NOT "evaluated".
GGML_API bool ggml_backend_is_ane_available(void);

// Largest token (spatial S) extent the backend is willing to compile a kernel
// for. mul_mat ops with more rows than this report unsupported and the scheduler
// falls back to the CPU backend (Expectations.md #13). Runtime-queryable, not a
// buried constant (Expectations.md #14).
GGML_API void ggml_backend_ane_set_max_tokens(int max_tokens);
GGML_API int  ggml_backend_ane_get_max_tokens(void);

// Maximum number of distinct weight matrices the backend will offload to ANE.
// Each offloaded weight becomes its own compiled ANE program, so this bounds
// both compile time and resident memory. 0 means unlimited. mul_mat ops whose
// weight was not selected report unsupported, so the scheduler keeps them on the
// CPU backend (Expectations.md #13). Runtime-tunable (Expectations.md #14).
GGML_API void ggml_backend_ane_set_max_weights(int max_weights);
GGML_API int  ggml_backend_ane_get_max_weights(void);

// Maximum size, in mebibytes, of a single weight matrix as presented to ANE
// (K * N * 2 bytes, FP16). Larger matrices report unsupported and stay on the
// CPU backend (Expectations.md #13). 0 means unlimited. Runtime-tunable.
GGML_API void ggml_backend_ane_set_max_weight_mb(int max_weight_mb);
GGML_API int  ggml_backend_ane_get_max_weight_mb(void);

// Proc-address names exposed via ggml_backend_reg_get_proc_address(), so callers
// that only have the dynamically loaded registry (no direct linking) can reach
// the telemetry and tunables.
#define GGML_ANE_PROC_EVAL_COUNT          "ane_eval_count"            // uint64_t (*)(void)
#define GGML_ANE_PROC_IS_AVAILABLE        "ane_is_available"          // bool (*)(void)
#define GGML_ANE_PROC_SET_MAX_TOKENS      "ane_set_max_tokens"        // void (*)(int)
#define GGML_ANE_PROC_GET_MAX_TOKENS      "ane_get_max_tokens"        // int (*)(void)
#define GGML_ANE_PROC_SET_MAX_WEIGHTS     "ane_set_max_weights"       // void (*)(int)
#define GGML_ANE_PROC_GET_MAX_WEIGHTS     "ane_get_max_weights"       // int (*)(void)
#define GGML_ANE_PROC_SET_MAX_WEIGHT_MB   "ane_set_max_weight_mb"     // void (*)(int)
#define GGML_ANE_PROC_GET_MAX_WEIGHT_MB   "ane_get_max_weight_mb"     // int (*)(void)

#ifdef __cplusplus
}
#endif
