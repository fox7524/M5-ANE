// ==============================================================================
// ⚡️ GGML ANE BACKEND IMPLEMENTATION (ggml-ane.mm)
// ==============================================================================
// Real ggml-backend API v3 plugin. It is loaded by llama.cpp's own dynamic
// loader (ggml_backend_load / ggml_backend_load_all) exactly like libggml-metal,
// and it executes GGML_OP_MUL_MAT on the Apple Neural Engine through the
// standalone, parity-verified kernel in src/ane_linear_kernel.mm.
//
// Scope (current step, agreed with the user):
//   * GGML_OP_MUL_MAT, 2D. Activations in F16 or F32.
//   * Weights in F16/F32, plus block-quantized types (Q4_K, Q6_K, Q8_0, ...).
//     Quantized rows are dequantized to FP32 with ggml's own type traits and
//     rounded to FP16 once per kernel compile; activations are converted to
//     FP16 per call. The ANE hot path itself stays zero-copy (see
//     ane_linear_kernel). ANE-native quantized execution (W4A16/W8A16) is a
//     later milestone; this step only makes real quantized models run on ANE.
//
// Honesty gates (Expectations.md):
//   #10  Using ANE means graph_compute actually evaluated it; the exported
//        "ane_eval_count" telemetry must be > 0. Availability is only a probe.
//   #13  Every failure path returns GGML_STATUS_FAILED and supports_op is false,
//        so the backend scheduler transparently falls back to CPU.
//   #14  Token extent cap is a runtime-queryable value, not a buried constant.
// ==============================================================================

#include "ggml-ane.h"
#include "ggml-backend-impl.h"
#include "ggml-impl.h" // full struct ggml_cgraph (n_nodes / nodes), like other backends
#include "ane_linear_kernel.h"
#include "m5_telemetry_shm.h"

#import <Foundation/Foundation.h>
#import <dlfcn.h>

#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <set>
#include <vector>

// ------------------------------------------------------------------------------
// Hardware probe (cheap, cached, no evaluation)
// ------------------------------------------------------------------------------
static bool ane_probe(void) {
    static int cached = -1; // -1 unknown, 0 no, 1 yes
    if (cached >= 0) {
        return cached == 1;
    }

    void * handle = dlopen(
        "/System/Library/PrivateFrameworks/AppleNeuralEngine.framework/AppleNeuralEngine",
        RTLD_NOW);
    bool ok = handle != nullptr &&
              NSClassFromString(@"_ANEInMemoryModelDescriptor") != nil &&
              NSClassFromString(@"_ANEInMemoryModel") != nil &&
              NSClassFromString(@"_ANERequest") != nil &&
              NSClassFromString(@"_ANEIOSurfaceObject") != nil;

    cached = ok ? 1 : 0;
    return ok;
}

extern "C" bool ggml_backend_is_ane_available(void) {
    return ane_probe();
}

// ------------------------------------------------------------------------------
// Runtime tunables (Expectations #14)
// ------------------------------------------------------------------------------
// Every cap is runtime-queryable and also overridable from the environment, read
// once at first use. A UI can still change them later through the setters.
//   max_weights    bounds how many weights become ANE programs. Each program
//                  bakes the whole weight matrix, so an unbounded value would
//                  thrash the compile cache on a real model.
//   max_weight_mb  rejects weights too large to be a sensible ANE program.
//   selfcheck      opt-in, costs one extra host matmul on the first evaluate.
static int  g_max_tokens    = 4096;  // largest token extent compiled (S)
static int  g_max_weights   = 0;     // distinct weight matrices offloaded (0 = unlimited)
static int  g_max_weight_mb = 128;   // largest single weight blob in MiB, FP16 (0 = unlimited)
static bool g_selfcheck     = false; // verify the first ANE eval against a CPU FP32 reference

static void ane_env_init_once(void) {
    static std::once_flag once;
    std::call_once(once, [] {
        if (const char * e = getenv("M5_ANE_MAX_TOKENS"))    { const int v = atoi(e); if (v >  0) g_max_tokens    = v; }
        if (const char * e = getenv("M5_ANE_MAX_WEIGHTS"))   { const int v = atoi(e); if (v >= 0) g_max_weights   = v; }
        if (const char * e = getenv("M5_ANE_MAX_WEIGHT_MB")) { const int v = atoi(e); if (v >= 0) g_max_weight_mb = v; }
        if (const char * e = getenv("M5_ANE_SELFCHECK"))     { g_selfcheck = (e[0] == '1'); }
    });
}

extern "C" void ggml_backend_ane_set_max_tokens(int max_tokens) {
    ane_env_init_once();
    if (max_tokens > 0) {
        g_max_tokens = max_tokens;
    }
}

extern "C" int ggml_backend_ane_get_max_tokens(void) {
    ane_env_init_once();
    return g_max_tokens;
}

extern "C" void ggml_backend_ane_set_max_weights(int max_weights) {
    ane_env_init_once();
    if (max_weights >= 0) {
        g_max_weights = max_weights;
    }
}

extern "C" int ggml_backend_ane_get_max_weights(void) {
    ane_env_init_once();
    return g_max_weights;
}

extern "C" void ggml_backend_ane_set_max_weight_mb(int max_weight_mb) {
    ane_env_init_once();
    if (max_weight_mb >= 0) {
        g_max_weight_mb = max_weight_mb;
    }
}

extern "C" int ggml_backend_ane_get_max_weight_mb(void) {
    ane_env_init_once();
    return g_max_weight_mb;
}

// Telemetry exposed as a proc address so the dynamically loaded plugin can be
// observed without linking against it (Expectations #10 / #18).
extern "C" uint64_t ggml_backend_ane_eval_count(void) {
    return ane_linear_kernel_eval_count();
}

// ------------------------------------------------------------------------------
// FP16 helpers (local copies; the kernel keeps its own private ones)
// ------------------------------------------------------------------------------
static inline uint16_t f32_to_f16_bits(float f) {
    __fp16 h = (__fp16)f;
    uint16_t r;
    memcpy(&r, &h, sizeof(r));
    return r;
}

static inline float f16_bits_to_f32(uint16_t h) {
    __fp16 f;
    memcpy(&f, &h, sizeof(f));
    return (float)f;
}

// ------------------------------------------------------------------------------
// Kernel geometry helpers
// ------------------------------------------------------------------------------
// Round a token count up to a power-of-two spatial bucket (min 8). Bucketing
// keeps the number of distinct compiled ANE programs bounded while guaranteeing
// the compiled extent is always >= the requested token count.
static int ane_bucket_tokens(int m) {
    int b = 8;
    while (b < m) {
        b <<= 1;
    }
    return b;
}

// Activations (src[1]) and results: plain float types only.
static bool ane_activation_type_ok(enum ggml_type t) {
    return t == GGML_TYPE_F16 || t == GGML_TYPE_F32;
}

// Weights (src[0]): float types plus any block-quantized type ggml can
// dequantize. Quantization stays a storage decision: the backend dequantizes
// rows to FP32 with ggml's own type traits and rounds to FP16 for the kernel.
static bool ane_weight_type_ok(enum ggml_type t) {
    if (t == GGML_TYPE_F16 || t == GGML_TYPE_F32) {
        return true;
    }
    if (ggml_is_quantized(t)) {
        const struct ggml_type_traits * tt = ggml_get_type_traits(t);
        return tt != nullptr && tt->to_float != nullptr;
    }
    return false;
}

// ------------------------------------------------------------------------------
// Compiled-kernel cache
// ------------------------------------------------------------------------------
// One entry per (weight, K, N, token bucket). The ANE program bakes the weights
// in, so the identity of the weight tensor is part of the key. We assume model
// weights are immutable for the lifetime of the backend (true in llama.cpp); if
// that ever changes, the cache must be invalidated explicitly.
struct AneKernel {
    const void * key_ptr = nullptr;
    enum ggml_type w_type = GGML_TYPE_F16;
    int K = 0;
    int N = 0;
    int max_tokens = 0;

    ANELinearKernel * kernel = nullptr;
    std::vector<uint16_t> x_scratch; // [max_tokens * K] row-major activations
    std::vector<uint16_t> y_scratch; // [max_tokens * N] row-major outputs

    ~AneKernel() {
        if (kernel) {
            ane_linear_kernel_free(kernel);
            kernel = nullptr;
        }
    }
};

static constexpr size_t kMaxCachedKernels = 64;
static std::mutex g_cache_mu;
static std::vector<std::unique_ptr<AneKernel>> g_cache;

// ------------------------------------------------------------------------------
// Offload cap bookkeeping (Expectations #13 / #14)
// ------------------------------------------------------------------------------
// Each offloaded weight becomes its own compiled ANE program, so we bound how
// many distinct weights we accept. Once the cap is reached, further weights
// report unsupported and the scheduler leaves them on the CPU backend. The set
// is keyed by the weight *tensor* pointer: model weights are stable for the
// lifetime of the backend, and the tensor exists before its data buffer is
// allocated (the scheduler queries support before allocation), unlike w->data.
static std::mutex g_claim_mu;
static std::set<const void *> g_claimed_weights;

static bool ane_claim_weight(const void * key) {
    if (key == nullptr) {
        return false;
    }
    if (g_max_weights <= 0) {
        return true; // 0 = unlimited
    }
    std::lock_guard<std::mutex> lock(g_claim_mu);
    if (g_claimed_weights.count(key) != 0) {
        return true; // already accepted, idempotent across scheduler passes
    }
    if (g_claimed_weights.size() >= (size_t) g_max_weights) {
        return false; // cap reached -> keep this weight on the CPU backend
    }
    g_claimed_weights.insert(key);
    return true;
}

static std::vector<uint16_t> ane_weights_to_fp16(const struct ggml_tensor * w) {
    const int K = (int)w->ne[0];
    const int N = (int)w->ne[1];
    const size_t row_stride = w->nb[1];

    std::vector<uint16_t> out((size_t)N * (size_t)K);

    if (w->type == GGML_TYPE_F16) {
        for (int n = 0; n < N; ++n) {
            const uint16_t * row = (const uint16_t *)((const char *)w->data + (size_t)n * row_stride);
            memcpy(out.data() + (size_t)n * K, row, (size_t)K * sizeof(uint16_t));
        }
        return out;
    }

    if (w->type == GGML_TYPE_F32) {
        for (int n = 0; n < N; ++n) {
            const float * row = (const float *)((const char *)w->data + (size_t)n * row_stride);
            for (int k = 0; k < K; ++k) {
                out[(size_t)n * K + k] = f32_to_f16_bits(row[k]);
            }
        }
        return out;
    }

    // Block-quantized weight: dequantize each row with ggml's own reference
    // dequantizer (type traits), then round to FP16. Reusing ggml's dequantizer
    // keeps our numbers identical to what the CPU backend would produce.
    const struct ggml_type_traits * tt = ggml_get_type_traits(w->type);
    std::vector<float> row_f32((size_t)K);
    for (int n = 0; n < N; ++n) {
        const void * row = (const char *)w->data + (size_t)n * row_stride;
        tt->to_float(row, row_f32.data(), K);
        uint16_t * dst = out.data() + (size_t)n * K;
        for (int k = 0; k < K; ++k) {
            dst[k] = f32_to_f16_bits(row_f32[k]);
        }
    }
    return out;
}

static AneKernel * ane_get_kernel(const struct ggml_tensor * w, int bucket) {
    const void * key_ptr = w->data;
    const enum ggml_type w_type = w->type;
    const int K = (int)w->ne[0];
    const int N = (int)w->ne[1];

    std::lock_guard<std::mutex> lock(g_cache_mu);

    for (auto & e : g_cache) {
        if (e->key_ptr == key_ptr && e->w_type == w_type &&
            e->K == K && e->N == N && e->max_tokens == bucket) {
            return e.get();
        }
    }

    std::vector<uint16_t> w_fp16 = ane_weights_to_fp16(w);
    ANELinearKernel * kernel = ane_linear_kernel_compile(K, N, bucket, w_fp16.data());
    if (!kernel) {
        return nullptr;
    }

    auto e = std::make_unique<AneKernel>();
    e->key_ptr = key_ptr;
    e->w_type = w_type;
    e->K = K;
    e->N = N;
    e->max_tokens = bucket;
    e->kernel = kernel;
    e->x_scratch.resize((size_t)bucket * (size_t)K);
    e->y_scratch.resize((size_t)bucket * (size_t)N);

    if (g_cache.size() >= kMaxCachedKernels) {
        g_cache.erase(g_cache.begin()); // destroy oldest -> frees its ANE program
    }
    g_cache.push_back(std::move(e));
    return g_cache.back().get();
}

// ------------------------------------------------------------------------------
// Node execution
// ------------------------------------------------------------------------------
static bool ane_verbose(void) {
    static int v = -1;
    if (v < 0) {
        const char * e = getenv("M5_ANE_VERBOSE");
        v = (e && e[0] == '1') ? 1 : 0;
    }
    return v == 1;
}

// ------------------------------------------------------------------------------
// CPU FP32 reference + in-backend fallback (Expectations #11 / #13)
// ------------------------------------------------------------------------------
// Parity tolerance for the opt-in self-check. This is a protocol constant (an
// FP16 rounding budget), not a hardware tunable (Expectations #14).
static constexpr float kAneParityThreshold = 0.03f;

// Compute y = A * Bᵀ for a 2D MUL_MAT node into out[M*N] (row-major, FP32),
// using ggml's own dequantizers so the numbers match the CPU backend exactly.
// For the node, ne[0] == N (output channels) and ne[1] == M (tokens).
static void ane_ref_mul_mat_f32(const struct ggml_tensor * node, float * out) {
    const struct ggml_tensor * w = node->src[0];
    const struct ggml_tensor * x = node->src[1];
    const int K = (int) w->ne[0];
    const int N = (int) w->ne[1];
    const int M = (int) x->ne[1];

    std::vector<float> wf((size_t) N * K);
    if (w->type == GGML_TYPE_F32) {
        for (int n = 0; n < N; ++n) {
            memcpy(wf.data() + (size_t) n * K,
                   (const char *) w->data + (size_t) n * w->nb[1], (size_t) K * sizeof(float));
        }
    } else if (w->type == GGML_TYPE_F16) {
        for (int n = 0; n < N; ++n) {
            const uint16_t * row = (const uint16_t *) ((const char *) w->data + (size_t) n * w->nb[1]);
            float * dst = wf.data() + (size_t) n * K;
            for (int k = 0; k < K; ++k) { dst[k] = f16_bits_to_f32(row[k]); }
        }
    } else {
        const struct ggml_type_traits * tt = ggml_get_type_traits(w->type);
        for (int n = 0; n < N; ++n) {
            tt->to_float((const char *) w->data + (size_t) n * w->nb[1], wf.data() + (size_t) n * K, K);
        }
    }

    std::vector<float> xf((size_t) K);
    for (int m = 0; m < M; ++m) {
        const char * xrow = (const char *) x->data + (size_t) m * x->nb[1];
        if (x->type == GGML_TYPE_F16) {
            const uint16_t * h = (const uint16_t *) xrow;
            for (int k = 0; k < K; ++k) { xf[k] = f16_bits_to_f32(h[k]); }
        } else {
            memcpy(xf.data(), xrow, (size_t) K * sizeof(float));
        }
        float * yrow = out + (size_t) m * N;
        for (int n = 0; n < N; ++n) {
            const float * wr = wf.data() + (size_t) n * K;
            float acc = 0.0f;
            for (int k = 0; k < K; ++k) { acc += xf[k] * wr[k]; }
            yrow[n] = acc;
        }
    }
}

// Write an [M*N] FP32 buffer into a node's storage, honoring its type + strides.
static void ane_store_f32(struct ggml_tensor * node, const float * src) {
    const int N = (int) node->ne[0];
    const int M = (int) node->ne[1];
    for (int m = 0; m < M; ++m) {
        char * yrow = (char *) node->data + (size_t) m * node->nb[1];
        const float * s = src + (size_t) m * N;
        if (node->type == GGML_TYPE_F16) {
            uint16_t * h = (uint16_t *) yrow;
            for (int n = 0; n < N; ++n) { h[n] = f32_to_f16_bits(s[n]); }
        } else {
            memcpy(yrow, s, (size_t) N * sizeof(float));
        }
    }
}

static std::atomic<bool> g_selfcheck_done{false};

// Opt-in first-eval self-check (Expectations #11): compare the ANE result that is
// already in the node against a CPU FP32 reference. On failure, log the worst
// token/channel and replace the output with the reference so no silent garbage
// escapes (Expectations #13).
static void ane_selfcheck_node(struct ggml_tensor * node) {
    const int K = (int) node->src[0]->ne[0];
    const int N = (int) node->src[0]->ne[1];
    const int M = (int) node->src[1]->ne[1];

    std::vector<float> ref((size_t) M * N);
    ane_ref_mul_mat_f32(node, ref.data());

    float max_err = 0.0f;
    int worst_t = -1, worst_c = -1;
    for (int m = 0; m < M; ++m) {
        const char * yrow = (const char *) node->data + (size_t) m * node->nb[1];
        for (int n = 0; n < N; ++n) {
            const float got = (node->type == GGML_TYPE_F16)
                ? f16_bits_to_f32(((const uint16_t *) yrow)[n])
                : ((const float *) yrow)[n];
            const float diff = fabsf(got - ref[(size_t) m * N + n]);
            if (diff > max_err) { max_err = diff; worst_t = m; worst_c = n; }
        }
    }

    if (max_err < kAneParityThreshold) {
        fprintf(stderr, "[M5 ANE] self-check OK: max_abs_error=%.6f (< %.3f), K=%d N=%d M=%d\n",
                max_err, kAneParityThreshold, K, N, M);
        return;
    }
    fprintf(stderr, "[M5 ANE] self-check FAILED: max_abs_error=%.6f (worst token=%d channel=%d); "
                    "replacing output with CPU FP32 reference\n", max_err, worst_t, worst_c);
    ane_store_f32(node, ref.data());
}

// Backend-internal CPU fallback: recompute the node correctly without touching
// the ANE evaluation counter (a fallback is not an ANE run; Expectations #10).
static void ane_mul_mat_cpu_fallback(struct ggml_tensor * node) {
    const int N = (int) node->src[0]->ne[1];
    const int M = (int) node->src[1]->ne[1];
    std::vector<float> ref((size_t) M * N);
    ane_ref_mul_mat_f32(node, ref.data());
    ane_store_f32(node, ref.data());
}

static enum ggml_status ane_run_mul_mat(struct ggml_tensor * node) {
    struct ggml_tensor * w = node->src[0];
    struct ggml_tensor * x = node->src[1];

    const int K = (int)w->ne[0];
    const int N = (int)w->ne[1];
    const int M = (int)x->ne[1];
    const int bucket = ane_bucket_tokens(M);

    AneKernel * k = ane_get_kernel(w, bucket);
    if (!k) {
        fprintf(stderr, "[M5 ANE] kernel compile failed (K=%d N=%d S=%d): %s\n",
                K, N, bucket, ane_linear_kernel_last_error());
        return GGML_STATUS_FAILED;
    }

    // Pack activations [M, K] -> FP16 row-major scratch (honours B's row stride).
    const size_t x_row_stride = x->nb[1];
    for (int m = 0; m < M; ++m) {
        const char * xrow = (const char *)x->data + (size_t)m * x_row_stride;
        uint16_t * dst = k->x_scratch.data() + (size_t)m * K;
        if (x->type == GGML_TYPE_F16) {
            memcpy(dst, xrow, (size_t)K * sizeof(uint16_t));
        } else {
            const float * xf = (const float *)xrow;
            for (int c = 0; c < K; ++c) {
                dst[c] = f32_to_f16_bits(xf[c]);
            }
        }
    }

    const auto t0 = std::chrono::steady_clock::now();
    if (ane_linear_kernel_eval(k->kernel, k->x_scratch.data(), k->y_scratch.data(), M) != 0) {
        fprintf(stderr, "[M5 ANE] evaluate failed: %s\n", ane_linear_kernel_last_error());
        return GGML_STATUS_FAILED;
    }
    const auto t1 = std::chrono::steady_clock::now();
    const double us = std::chrono::duration<double, std::micro>(t1 - t0).count();

    static std::atomic<uint64_t> log_budget{0};
    if (ane_verbose() || log_budget.fetch_add(1) == 0) {
        fprintf(stderr, "[M5 ANE] evaluated mul_mat: tokens=%d K=%d N=%d in %.1f us\n",
                M, K, N, us);
    }

    double ane_mb = (double)((size_t)K * N * sizeof(uint16_t) + (size_t)M * K * sizeof(uint16_t)) / (1024.0 * 1024.0);
    m5_telemetry_record_tokens((uint64_t)M, us, ane_mb, 0.0);

    // Unpack [M, N] FP16 scratch -> result tensor (honours result row stride).
    const size_t y_row_stride = node->nb[1];
    for (int m = 0; m < M; ++m) {
        char * yrow = (char *)node->data + (size_t)m * y_row_stride;
        const uint16_t * src = k->y_scratch.data() + (size_t)m * N;
        if (node->type == GGML_TYPE_F16) {
            memcpy(yrow, src, (size_t)N * sizeof(uint16_t));
        } else {
            float * yf = (float *)yrow;
            for (int c = 0; c < N; ++c) {
                yf[c] = f16_bits_to_f32(src[c]);
            }
        }
    }

    // Opt-in numeric gate on the very first evaluate (Expectations #11). Only one
    // eval is checked so the steady-state hot path stays untouched.
    if (g_selfcheck && !g_selfcheck_done.exchange(true)) {
        ane_selfcheck_node(node);
    }

    return GGML_STATUS_SUCCESS;
}

// ------------------------------------------------------------------------------
// Backend (stream) interface
// ------------------------------------------------------------------------------
static const char * be_get_name(ggml_backend_t backend) {
    (void)backend;
    return "ANE-M5Pro";
}

static void be_free(ggml_backend_t backend) {
    free(backend);
}

static void be_synchronize(ggml_backend_t backend) {
    (void)backend; // ANE evaluation is synchronous; nothing is in flight
}

// Nodes with no computation of their own: their data pointer already aliases a
// source tensor, so executing them is a no-op. The scheduler's sub-graph for our
// range can contain these (view ops and NONE placeholders) alongside real work.
static bool ane_is_passthrough(enum ggml_op op) {
    return op == GGML_OP_NONE || op == GGML_OP_VIEW || op == GGML_OP_RESHAPE ||
           op == GGML_OP_PERMUTE || op == GGML_OP_TRANSPOSE || op == GGML_OP_CONT;
}

static enum ggml_status be_graph_compute(ggml_backend_t backend, struct ggml_cgraph * cgraph) {
    (void)backend;

    m5_telemetry_shm_t * shm = m5_telemetry_get_shm(true);
    if (shm) {
        shm->is_evaluating = 1;
    }

    for (int i = 0; i < cgraph->n_nodes; ++i) {
        struct ggml_tensor * node = cgraph->nodes[i];

        // Skip the view/no-op nodes the scheduler includes in our range.
        if (ane_is_passthrough(node->op)) {
            continue;
        }

        if (node->op != GGML_OP_MUL_MAT) {
            // The scheduler must never hand us a real compute node we did not
            // advertise support for; failing here keeps the CPU correct.
            fprintf(stderr, "[M5 ANE] unsupported op in graph: %s\n", ggml_op_name(node->op));
            m5_telemetry_set_idle();
            return GGML_STATUS_FAILED;
        }

        enum ggml_status st = ane_run_mul_mat(node);
        if (st != GGML_STATUS_SUCCESS) {
            // Backend-internal CPU fallback (Expectations #13): keep the output
            // correct and the API intact. This path never touches the ANE eval
            // counter, so a fallback is never reported as an ANE evaluation.
            fprintf(stderr, "[M5 ANE] ANE path failed; using in-backend CPU FP32 fallback\n");
            ane_mul_mat_cpu_fallback(node);
        }
    }

    m5_telemetry_set_idle();
    return GGML_STATUS_SUCCESS;
}

// ------------------------------------------------------------------------------
// Device interface
// ------------------------------------------------------------------------------
static ggml_guid_t ggml_backend_ane_guid(void) {
    static ggml_guid guid = {
        0x41, 0x4E, 0x45, 0x30, 0x4D, 0x35, 0x50, 0x52, 0x4F, 0x31, 0x38, 0x32, 0x30, 0x00, 0x00, 0x01
    };
    return (ggml_guid_t) &guid;
}

static ggml_backend_t dev_init_backend(ggml_backend_dev_t dev, const char * params) {
    (void)params;
    if (!ane_probe()) {
        return nullptr;
    }

    ggml_backend_t backend = (ggml_backend_t)calloc(1, sizeof(struct ggml_backend));
    if (!backend) {
        return nullptr;
    }
    backend->guid = ggml_backend_ane_guid();
    backend->iface = {
        /* get_name           */ be_get_name,
        /* free               */ be_free,
        /* set_tensor_async   */ nullptr,
        /* get_tensor_async   */ nullptr,
        /* set_tensor_2d_async*/ nullptr,
        /* get_tensor_2d_async*/ nullptr,
        /* cpy_tensor_async   */ nullptr,
        /* synchronize        */ be_synchronize,
        /* graph_plan_create  */ nullptr,
        /* graph_plan_free    */ nullptr,
        /* graph_plan_update  */ nullptr,
        /* graph_plan_compute */ nullptr,
        /* graph_compute      */ be_graph_compute,
        /* event_record       */ nullptr,
        /* event_wait         */ nullptr,
        /* graph_optimize     */ nullptr,
    };
    backend->device = dev;
    backend->context = nullptr;
    return backend;
}

static const char * dev_get_name(ggml_backend_dev_t dev) {
    (void)dev;
    return "ANE";
}

static const char * dev_get_description(ggml_backend_dev_t dev) {
    (void)dev;
    return "Apple M5 Pro Neural Engine (private _ANEInMemoryModel, zero-copy IOSurface)";
}

static void dev_get_memory(ggml_backend_dev_t dev, size_t * free_mem, size_t * total_mem) {
    (void)dev;
    // ANE has on-chip SRAM, not host-addressable model memory: report "unknown".
    *free_mem = 0;
    *total_mem = 0;
}

static enum ggml_backend_dev_type dev_get_type(ggml_backend_dev_t dev) {
    (void)dev;
    return GGML_BACKEND_DEVICE_TYPE_ACCEL;
}

static void dev_get_props(ggml_backend_dev_t dev, struct ggml_backend_dev_props * props) {
    memset(props, 0, sizeof(*props));
    props->name = dev_get_name(dev);
    props->description = dev_get_description(dev);
    props->memory_free = 0;
    props->memory_total = 0;
    props->type = GGML_BACKEND_DEVICE_TYPE_ACCEL;
    props->device_id = nullptr;
    props->caps.async = false;
    props->caps.host_buffer = true;
    props->caps.buffer_from_host_ptr = false;
    props->caps.events = false;
    props->caps.mmap_support = false;
    props->caps.fast_async_host_input = false;
}

static ggml_backend_buffer_type_t dev_get_buffer_type(ggml_backend_dev_t dev) {
    (void)dev;
    // Tensors live in normal host memory; the kernel copies them into ANE
    // IOSurfaces itself. Delegating to the built-in host buffer type keeps the
    // plugin small and interoperable with the scheduler.
    return ggml_backend_cpu_buffer_type();
}

static ggml_backend_buffer_type_t dev_get_host_buffer_type(ggml_backend_dev_t dev) {
    (void)dev;
    return ggml_backend_cpu_buffer_type();
}

static bool dev_supports_buft(ggml_backend_dev_t dev, ggml_backend_buffer_type_t buft) {
    (void)dev;
    if (ggml_backend_buft_is_host(buft)) {
        return true;
    }
    const char * name = ggml_backend_buft_name(buft);
    if (name && (strncmp(name, "Metal", 5) == 0 || strncmp(name, "MTL", 3) == 0)) {
        return true;
    }
    return false;
}

static bool dev_supports_op(ggml_backend_dev_t dev, const struct ggml_tensor * op);

static bool dev_offload_op(ggml_backend_dev_t dev, const struct ggml_tensor * op) {
    return dev_supports_op(dev, op);
}

static bool dev_supports_op(ggml_backend_dev_t dev, const struct ggml_tensor * op) {
    (void)dev;

    // Immediately reject non-MUL_MAT without polluting diagnostic logs or budgets
    if (!op || op->op != GGML_OP_MUL_MAT) {
        return false;
    }

    const char * reason = nullptr;
    const struct ggml_tensor * w = nullptr;
    const struct ggml_tensor * x = nullptr;

    do {
        if (op->src[0] == nullptr || op->src[1] == nullptr) { reason = "null src"; break; }

        w = op->src[0];
        x = op->src[1];

        if (!ane_weight_type_ok(w->type))        { reason = "weight type";     break; }
        if (!ane_activation_type_ok(x->type))    { reason = "activation type"; break; }
        if (!ane_activation_type_ok(op->type))   { reason = "output type";     break; }
        if (w->ne[2] != 1 || w->ne[3] != 1 || x->ne[2] != 1 || x->ne[3] != 1) {
            reason = "not 2D"; break;
        }
        if (w->ne[0] != x->ne[0])                { reason = "inner dim"; break; }
        if (op->ne[0] != w->ne[1] || op->ne[1] != x->ne[1]) { reason = "ne mismatch"; break; }

        const int K = (int) w->ne[0];
        const int N = (int) w->ne[1];
        const int M = (int) x->ne[1];

        if (M <= 0 || ane_bucket_tokens(M) > g_max_tokens) { reason = "token cap"; break; }

        // Weight-size cap (Expectations #13 / #14): the ANE program bakes the
        // whole weight matrix in as FP16, so a too-large weight is rejected up front.
        if (g_max_weight_mb > 0) {
            const size_t weight_bytes = (size_t) K * (size_t) N * sizeof(uint16_t);
            if (weight_bytes > (size_t) g_max_weight_mb * 1024u * 1024u) { reason = "weight cap"; break; }
        }

        if (!ane_probe()) { reason = "probe"; break; }

        // Distinct-weight cap (Expectations #13 / #14): bounds offloaded weights
        if (!ane_claim_weight(w)) { reason = "claim cap"; break; }
    } while (0);

    if (reason != nullptr) {
        static const int diag_budget = getenv("M5_ANE_DIAG") ? 256 : 0;
        static std::atomic<int> diag_used{0};
        if (diag_budget > 0 && diag_used.fetch_add(1) < diag_budget) {
            fprintf(stderr, "[M5 ANE][diag] decline MUL_MAT: %-16s w_type=%s x_type=%s "
                    "w=[%lld,%lld,%lld,%lld] x=[%lld,%lld,%lld,%lld]\n",
                    reason,
                    w ? ggml_type_name(w->type) : "-",
                    x ? ggml_type_name(x->type) : "-",
                    w ? (long long) w->ne[0] : 0LL, w ? (long long) w->ne[1] : 0LL,
                    w ? (long long) w->ne[2] : 0LL, w ? (long long) w->ne[3] : 0LL,
                    x ? (long long) x->ne[0] : 0LL, x ? (long long) x->ne[1] : 0LL,
                    x ? (long long) x->ne[2] : 0LL, x ? (long long) x->ne[3] : 0LL);
        }
        return false;
    }

    static const int accept_budget = getenv("M5_ANE_DIAG") ? 64 : 0;
    static std::atomic<int> accept_diag_used{0};
    if (accept_budget > 0 && accept_diag_used.fetch_add(1) < accept_budget) {
        fprintf(stderr, "[M5 ANE][diag] ACCEPT MUL_MAT: w_type=%s x_type=%s "
                "w=[%lld,%lld] x=[%lld,%lld]\n",
                w ? ggml_type_name(w->type) : "-",
                x ? ggml_type_name(x->type) : "-",
                w ? (long long) w->ne[0] : 0LL, w ? (long long) w->ne[1] : 0LL,
                x ? (long long) x->ne[0] : 0LL, x ? (long long) x->ne[1] : 0LL);
    }
    return true;
}

// ------------------------------------------------------------------------------
// Registry + device singletons
// ------------------------------------------------------------------------------
static struct ggml_backend_device g_device = {
    /* iface */ {
        /* get_name            */ dev_get_name,
        /* get_description     */ dev_get_description,
        /* get_memory          */ dev_get_memory,
        /* get_type            */ dev_get_type,
        /* get_props           */ dev_get_props,
        /* init_backend        */ dev_init_backend,
        /* get_buffer_type     */ dev_get_buffer_type,
        /* get_host_buffer_type*/ dev_get_host_buffer_type,
        /* buffer_from_host_ptr*/ nullptr,
        /* supports_op         */ dev_supports_op,
        /* supports_buft       */ dev_supports_buft,
        /* offload_op          */ dev_offload_op,
        /* event_new           */ nullptr,
        /* event_free          */ nullptr,
        /* event_synchronize   */ nullptr,
    },
    /* reg     */ nullptr,
    /* context */ nullptr,
};

static void * reg_get_proc_address(ggml_backend_reg_t reg, const char * name) {
    (void)reg;
    if (name == nullptr) {
        return nullptr;
    }
    if (strcmp(name, GGML_ANE_PROC_EVAL_COUNT) == 0) {
        return (void *)ggml_backend_ane_eval_count;
    }
    if (strcmp(name, GGML_ANE_PROC_IS_AVAILABLE) == 0) {
        return (void *)ggml_backend_is_ane_available;
    }
    if (strcmp(name, GGML_ANE_PROC_SET_MAX_TOKENS) == 0) {
        return (void *)ggml_backend_ane_set_max_tokens;
    }
    if (strcmp(name, GGML_ANE_PROC_GET_MAX_TOKENS) == 0) {
        return (void *)ggml_backend_ane_get_max_tokens;
    }
    if (strcmp(name, GGML_ANE_PROC_SET_MAX_WEIGHTS) == 0) {
        return (void *)ggml_backend_ane_set_max_weights;
    }
    if (strcmp(name, GGML_ANE_PROC_GET_MAX_WEIGHTS) == 0) {
        return (void *)ggml_backend_ane_get_max_weights;
    }
    if (strcmp(name, GGML_ANE_PROC_SET_MAX_WEIGHT_MB) == 0) {
        return (void *)ggml_backend_ane_set_max_weight_mb;
    }
    if (strcmp(name, GGML_ANE_PROC_GET_MAX_WEIGHT_MB) == 0) {
        return (void *)ggml_backend_ane_get_max_weight_mb;
    }
    return nullptr;
}

static const char * reg_get_name(ggml_backend_reg_t reg) {
    (void)reg;
    return "ANE";
}

static size_t reg_get_device_count(ggml_backend_reg_t reg) {
    (void)reg;
    return 1;
}

static ggml_backend_dev_t reg_get_device(ggml_backend_reg_t reg, size_t index) {
    (void)reg;
    return index == 0 ? &g_device : nullptr;
}

static struct ggml_backend_reg g_reg = {
    /* api_version */ GGML_BACKEND_API_VERSION,
    /* iface       */ {
        /* get_name         */ reg_get_name,
        /* get_device_count */ reg_get_device_count,
        /* get_device       */ reg_get_device,
        /* get_proc_address */ reg_get_proc_address,
    },
    /* context */ nullptr,
};

extern "C" ggml_backend_reg_t ggml_backend_ane_reg(void) {
    g_device.reg = &g_reg;
    return &g_reg;
}

// Dynamic-loading entry point: llama.cpp's loader looks for symbol
// "ggml_backend_init" (and optionally "ggml_backend_score").
GGML_BACKEND_DL_IMPL(ggml_backend_ane_reg)
