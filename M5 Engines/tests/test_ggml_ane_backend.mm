// ==============================================================================
// ⚡️ GGML ANE BACKEND VERIFICATION (test_ggml_ane_backend.mm)
// ==============================================================================
// Integration proof that libggml-ane.dylib mounts into a real ggml pipeline.
//
// This is the test Expectations.md #20 demands: the plugin is NOT trusted until
// it is loaded the same way llama.cpp loads backends (ggml_backend_load), fed a
// real GGML_OP_MUL_MAT graph, and its output checked against a CPU FP32
// reference (Expectations #10 telemetry + #11 parity).
//
// Gate (both must hold, else FAIL):
//   * ane_eval_count (proc address) increases across graph_compute  -> ANE ran
//   * max_abs_error vs cblas_sgemm (FP32) < threshold               -> parity
//
// Two cases are exercised:
//   (1) F16 weight  - the geometry the standalone kernel test already passes.
//   (2) Q4_K weight - a real block-quantized type. The backend dequantizes the
//       weight to FP32 with ggml's own type traits and rounds to FP16 before the
//       kernel; the CPU reference dequantizes the SAME bytes to FP32, so the
//       only residual is FP16 rounding. This proves real quantized models can
//       run on ANE (the point of adding quantized support).
//
// Tensor memory layouts line up exactly with the kernel geometry:
//   w [K,N] row-major  == W[N,K] row-major  (kernel weight layout)
//   x [K,M] row-major  == X[M,K] row-major  (kernel activation layout)
//   y [N,M] row-major  == Y[M,N] row-major  (kernel output layout)
// so a straight cblas_sgemm reference applies verbatim.
// ==============================================================================

#import <Foundation/Foundation.h>
#import <Accelerate/Accelerate.h>

#include <iostream>
#include <iomanip>
#include <vector>
#include <cmath>
#include <cstring>

#include "ggml.h"
#include "ggml-backend.h"
#include "ggml-alloc.h"
#include "ggml-ane.h"

static int g_failures = 0;
static void check(bool cond, const char *what) {
    std::cout << (cond ? "  [PASS] " : "  [FAIL] ") << what << std::endl;
    if (!cond) g_failures++;
}

// Run one MUL_MAT case on the ANE backend and audit it against CPU FP32.
static void run_case(ggml_backend_t backend,
                     uint64_t (*eval_count_fn)(void),
                     const char * label,
                     enum ggml_type wtype,
                     int K, int N, int M,
                     float threshold) {
    std::cout << "\n--- case: " << label << " (K=" << K << " N=" << N
              << " M=" << M << ") ---\n";

    const size_t ctx_size = ggml_tensor_overhead() * 8 + ggml_graph_overhead();
    struct ggml_init_params ip = { ctx_size, nullptr, /*no_alloc=*/true };
    struct ggml_context * ctx = ggml_init(ip);

    struct ggml_tensor * w = ggml_new_tensor_2d(ctx, wtype,  K, N); // [K,N]
    struct ggml_tensor * x = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, K, M); // [K,M]
    struct ggml_tensor * y = ggml_mul_mat(ctx, w, x);               // [N,M] F32

    check(y->type == GGML_TYPE_F32, "mul_mat result type is F32");
    check(ggml_backend_supports_op(backend, y), "backend supports the MUL_MAT node");

    ggml_backend_buffer_t buf = ggml_backend_alloc_ctx_tensors_from_buft(ctx, ggml_backend_cpu_buffer_type());
    check(buf != nullptr, "host buffer allocated for graph tensors");
    if (!buf) { ggml_free(ctx); return; }

    // ----- deterministic inputs ------------------------------------------
    std::vector<float> X_f32((size_t)M * K);
    std::vector<float> W_f32((size_t)N * K);
    std::vector<float> W_ref((size_t)N * K);
    std::vector<float> Y_ref((size_t)M * N, 0.0f);

    srand(42);
    for (size_t i = 0; i < X_f32.size(); ++i) {
        X_f32[i] = ((float)(rand() % 2000) - 1000.0f) / 1000.0f; // [-1, 1]
    }
    for (size_t i = 0; i < W_f32.size(); ++i) {
        W_f32[i] = ((float)(rand() % 2000) - 1000.0f) / 2000.0f; // [-0.5, 0.5]
    }

    // ----- write weights into the tensor + build the reference -----------
    if (wtype == GGML_TYPE_F16) {
        uint16_t * wd = (uint16_t *) w->data;
        for (size_t i = 0; i < W_f32.size(); ++i) {
            wd[i] = ggml_fp32_to_fp16(W_f32[i]);
        }
        for (size_t i = 0; i < W_f32.size(); ++i) {
            W_ref[i] = ggml_fp16_to_fp32(wd[i]);
        }
    } else if (wtype == GGML_TYPE_F32) {
        memcpy(w->data, W_f32.data(), W_f32.size() * sizeof(float));
        W_ref = W_f32;
    } else {
        // Block-quantized: quantize with ggml, then dequantize the exact bytes
        // back to FP32 for the reference (same data the backend will dequantize).
        // A dummy importance matrix is only needed by the IQ types that require
        // one; ggml asserts on those otherwise.
        std::vector<float> imatrix(K, 1.0f);
        const float * im = ggml_quantize_requires_imatrix(wtype) ? imatrix.data() : nullptr;
        ggml_quantize_chunk(wtype, W_f32.data(), w->data, 0, N, K, im);
        const struct ggml_type_traits * tt = ggml_get_type_traits(wtype);
        for (int n = 0; n < N; ++n) {
            const void * row = (const char *)w->data + (size_t)n * w->nb[1];
            tt->to_float(row, W_ref.data() + (size_t)n * K, K);
        }
    }

    float * xd = (float *) x->data; // [M,K] f32
    memcpy(xd, X_f32.data(), X_f32.size() * sizeof(float));

    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans,
                M, N, K, 1.0f,
                X_f32.data(), K, W_ref.data(), K, 0.0f, Y_ref.data(), N);

    // ----- compute on ANE -------------------------------------------------
    struct ggml_cgraph * gf = ggml_new_graph(ctx);
    ggml_build_forward_expand(gf, y);
    check(ggml_graph_n_nodes(gf) == 1, "graph contains exactly one node (MUL_MAT)");

    const uint64_t c_before = eval_count_fn ? eval_count_fn() : 0;
    enum ggml_status st = ggml_backend_graph_compute(backend, gf);
    const uint64_t c_after  = eval_count_fn ? eval_count_fn() : 0;

    check(st == GGML_STATUS_SUCCESS, "ggml_backend_graph_compute returned SUCCESS");
    check(c_after > c_before, "ane_eval_count increased (ANE actually evaluated)");

    // ----- parity audit vs CPU FP32 --------------------------------------
    const float * Y = (const float *) y->data; // [M,N]
    float max_abs_err = 0.0f;
    int worst_t = -1, worst_c = -1;
    for (int t = 0; t < M; ++t) {
        for (int c = 0; c < N; ++c) {
            float diff = std::fabs(Y_ref[(size_t)t * N + c] - Y[(size_t)t * N + c]);
            if (diff > max_abs_err) { max_abs_err = diff; worst_t = t; worst_c = c; }
        }
    }
    std::cout << std::fixed << std::setprecision(6);
    std::cout << "[*] Parity: max_abs_error=" << max_abs_err
              << " (worst token=" << worst_t << ", channel=" << worst_c << ")\n";

    check(max_abs_err < threshold, "max_abs_error under parity threshold");
    if (max_abs_err >= threshold) {
        std::cerr << "      worst mismatch: ref=" << Y_ref[(size_t)worst_t * N + worst_c]
                  << " ane=" << Y[(size_t)worst_t * N + worst_c] << std::endl;
    }

    ggml_backend_buffer_free(buf);
    ggml_free(ctx);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        const char * plugin_path = (argc > 1) ? argv[1] : "build/libggml-ane.dylib";

        std::cout << "====================================================================\n";
        std::cout << "⚡️ GGML ANE BACKEND INTEGRATION TEST (Apple M5 Pro)\n";
        std::cout << "Gate: ane_eval_count > 0 AND max_abs_error vs CPU FP32 under threshold\n";
        std::cout << "====================================================================\n";

        // -------- 1. Load the plugin the way llama.cpp does -------------------
        std::cout << "[*] Loading plugin via ggml_backend_load: " << plugin_path << "\n";
        ggml_backend_reg_t reg = ggml_backend_load(plugin_path);
        check(reg != nullptr, "ggml_backend_load returned a registry (ggml_backend_init found)");
        if (!reg) { return 1; }

        // -------- 2. Sanity: identity + telemetry proc addresses -------------
        std::cout << "[*] Registry name: " << ggml_backend_reg_name(reg) << "\n";
        auto eval_count_fn = (uint64_t (*)(void)) ggml_backend_reg_get_proc_address(reg, GGML_ANE_PROC_EVAL_COUNT);
        auto avail_fn      = (bool     (*)(void)) ggml_backend_reg_get_proc_address(reg, GGML_ANE_PROC_IS_AVAILABLE);
        check(eval_count_fn != nullptr, "proc address ane_eval_count resolved");
        check(avail_fn != nullptr,      "proc address ane_is_available resolved");
        check(avail_fn != nullptr && avail_fn(), "ane_is_available() reports ANE reachable");

        // -------- 2b. Offload caps are runtime-tunable (Expectations #14) -----
        // The backend defaults to a conservative offload budget (1 weight) so a
        // real multi-GB model cannot thrash the ANE compile cache. This test
        // exercises six distinct weights, so it raises the caps through the
        // public proc addresses, proving they are adjustable at runtime.
        auto set_max_weights   = (void (*)(int)) ggml_backend_reg_get_proc_address(reg, GGML_ANE_PROC_SET_MAX_WEIGHTS);
        auto get_max_weights   = (int  (*)(void)) ggml_backend_reg_get_proc_address(reg, GGML_ANE_PROC_GET_MAX_WEIGHTS);
        auto set_max_weight_mb = (void (*)(int)) ggml_backend_reg_get_proc_address(reg, GGML_ANE_PROC_SET_MAX_WEIGHT_MB);
        auto get_max_weight_mb = (int  (*)(void)) ggml_backend_reg_get_proc_address(reg, GGML_ANE_PROC_GET_MAX_WEIGHT_MB);
        check(set_max_weights && get_max_weights && set_max_weight_mb && get_max_weight_mb,
              "offload-cap proc addresses resolved");
        if (set_max_weights)   set_max_weights(0);   // 0 == unlimited distinct weights
        if (set_max_weight_mb) set_max_weight_mb(0); // 0 == unlimited single-weight size
        std::cout << "[*] offload caps now: max_weights="
                  << (get_max_weights ? get_max_weights() : -1)
                  << " (0=unlimited), max_weight_mb="
                  << (get_max_weight_mb ? get_max_weight_mb() : -1)
                  << " (0=unlimited)\n";

        // -------- 3. Device -> backend --------------------------------------
        ggml_backend_dev_t dev = ggml_backend_reg_dev_get(reg, 0);
        check(dev != nullptr, "registry exposes device index 0");
        std::cout << "[*] Device: " << ggml_backend_dev_description(dev) << "\n";

        ggml_backend_t backend = dev ? ggml_backend_dev_init(dev, nullptr) : nullptr;
        check(backend != nullptr, "ggml_backend_dev_init succeeded");
        if (!backend) { return 1; }

        // -------- 4. Cases ---------------------------------------------------
        const int K = 4096;
        const int N = 4096;
        const int M = 40;

        run_case(backend, eval_count_fn, "F16 weight", GGML_TYPE_F16, K, N, M, 0.0300f);
        run_case(backend, eval_count_fn, "Q8_0 weight", GGML_TYPE_Q8_0, K, N, M, 0.0300f);
        run_case(backend, eval_count_fn, "Q6_K weight", GGML_TYPE_Q6_K, K, N, M, 0.0300f);
        run_case(backend, eval_count_fn, "Q5_K weight", GGML_TYPE_Q5_K, K, N, M, 0.0300f);
        run_case(backend, eval_count_fn, "Q4_K weight", GGML_TYPE_Q4_K, K, N, M, 0.0300f);
        run_case(backend, eval_count_fn, "Q3_K weight", GGML_TYPE_Q3_K, K, N, M, 0.0300f);

        ggml_backend_free(backend);
        // NOTE: ggml_backend_load() registers the backend globally and cannot be
        // safely unloaded (same as every other ggml backend); process exit cleans up.

        std::cout << "\n--------------------------------------------------------------------\n";
        if (g_failures == 0) {
            std::cout << "🚀 [GGML ANE BACKEND] SUCCESS: plugin mounts and evaluates F16 + quantized on ANE.\n";
            std::cout << "====================================================================\n";
            return 0;
        }
        std::cerr << "❌ [GGML ANE BACKEND] FAILURE: " << g_failures << " check(s) failed.\n";
        std::cout << "====================================================================\n";
        return 1;
    }
}
