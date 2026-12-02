// ==============================================================================
// ⚡️ ANE LINEAR KERNEL VERIFICATION (test_ane_linear_kernel.mm)
// ==============================================================================
// Standalone proof that the ane_linear_kernel module works on its own.
// Expectations.md #20: a module may not be mounted into the pipeline until this
// binary passes. #10/#11: the gate is telemetry counter > 0 AND FP32 parity.
//
// Checks:
//   1. eval counter starts at 0
//   2. compile succeeds
//   3. eval returns 0 and counter becomes 1
//   4. max_abs_error vs CPU FP32 cblas_sgemm < 0.03 (FP16 tolerance)
//   5. kernel is reusable: a second eval succeeds and counter becomes 2
//   6. graceful failure: eval with tokens > max_tokens returns negative
//   7. free does not touch ANE again (counter frozen)
// ==============================================================================

#import <Foundation/Foundation.h>
#import <Accelerate/Accelerate.h>
#include <iostream>
#include <iomanip>
#include <vector>
#include <cmath>
#include <cstring>

#include "ane_linear_kernel.h"

static inline uint16_t fp32_to_fp16(float f) {
    __fp16 h = (__fp16)f;
    uint16_t r;
    memcpy(&r, &h, sizeof(r));
    return r;
}

static inline float fp16_to_fp32(uint16_t h) {
    __fp16 f;
    memcpy(&f, &h, sizeof(h));
    return (float)f;
}

static int g_failures = 0;
static void check(bool cond, const char *what) {
    std::cout << (cond ? "  [PASS] " : "  [FAIL] ") << what << std::endl;
    if (!cond) g_failures++;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================\n";
        std::cout << "⚡️ ANE LINEAR KERNEL MODULE VERIFICATION (Apple M5 Pro)\n";
        std::cout << "Gate: eval_count > 0 AND max_abs_error < 0.03 vs CPU FP32\n";
        std::cout << "====================================================================\n";

        // Dimensions mirror the verified parity bridge (K=N=4096, ANE share=40).
        const int M_TOKENS = 40;   // tokens evaluated on ANE
        const int MAX_TOK  = 64;   // compiled spatial extent (>= M_TOKENS)
        const int K = 4096;
        const int N = 4096;

        std::cout << "[*] Configuration: tokens=" << M_TOKENS
                  << " max_tokens=" << MAX_TOK
                  << " K=" << K << " N=" << N << "\n";

        // 1. Counter starts at zero
        check(ane_linear_kernel_eval_count() == 0, "eval counter starts at 0");

        // 2. Deterministic inputs
        std::vector<float>    X_f32((size_t)M_TOKENS * K);
        std::vector<uint16_t> X_fp16((size_t)M_TOKENS * K);
        std::vector<float>    W_f32((size_t)N * K);
        std::vector<uint16_t> W_fp16((size_t)N * K);

        srand(42);
        for (size_t i = 0; i < X_f32.size(); ++i) {
            float v = ((float)(rand() % 2000) - 1000.0f) / 1000.0f; // [-1, 1]
            X_f32[i] = v; X_fp16[i] = fp32_to_fp16(v);
        }
        for (size_t i = 0; i < W_f32.size(); ++i) {
            float v = ((float)(rand() % 2000) - 1000.0f) / 2000.0f; // [-0.5, 0.5]
            W_f32[i] = v; W_fp16[i] = fp32_to_fp16(v);
        }

        // 3. CPU FP32 ground truth
        std::vector<float> Y_ref((size_t)M_TOKENS * N, 0.0f);
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans,
                    M_TOKENS, N, K, 1.0f,
                    X_f32.data(), K, W_f32.data(), K, 0.0f, Y_ref.data(), N);

        // 4. Compile kernel
        std::cout << "[*] Compiling ANE kernel via module..." << std::endl;
        ANELinearKernel *k = ane_linear_kernel_compile(K, N, MAX_TOK, W_fp16.data());
        if (!k) {
            std::cerr << "  [FAIL] compile returned NULL: "
                      << ane_linear_kernel_last_error() << std::endl;
            return 1;
        }
        check(k != nullptr, "compile succeeded");

        // 5. First eval
        std::vector<uint16_t> Y_ane((size_t)M_TOKENS * N);
        int rc = ane_linear_kernel_eval(k, X_fp16.data(), Y_ane.data(), M_TOKENS);
        check(rc == 0, "first eval returned 0");
        check(ane_linear_kernel_eval_count() == 1, "eval counter == 1 (ANE actually evaluated)");

        // 6. Parity audit
        float max_abs_err = 0.0f;
        int worst_t = -1, worst_c = -1;
        for (int t = 0; t < M_TOKENS; ++t) {
            for (int c = 0; c < N; ++c) {
                float diff = std::fabs(Y_ref[(size_t)t * N + c] - fp16_to_fp32(Y_ane[(size_t)t * N + c]));
                if (diff > max_abs_err) { max_abs_err = diff; worst_t = t; worst_c = c; }
            }
        }
        std::cout << std::fixed << std::setprecision(6);
        std::cout << "[*] Parity: max_abs_error=" << max_abs_err
                  << " (worst token=" << worst_t << ", channel=" << worst_c << ")\n";

        const float THRESHOLD = 0.0300f; // FP16 GEMM tolerance for K=4096
        check(max_abs_err < THRESHOLD, "max_abs_error < 0.03 (FP32 parity gate)");
        if (max_abs_err >= THRESHOLD) {
            std::cerr << "      worst mismatch: ref=" << Y_ref[(size_t)worst_t * N + worst_c]
                      << " ane=" << fp16_to_fp32(Y_ane[(size_t)worst_t * N + worst_c]) << std::endl;
        }

        // 7. Reusability: second eval must succeed and bump counter
        rc = ane_linear_kernel_eval(k, X_fp16.data(), Y_ane.data(), M_TOKENS);
        check(rc == 0, "second eval returned 0 (kernel reusable)");
        check(ane_linear_kernel_eval_count() == 2, "eval counter == 2 (no re-compile)");

        // 8. Graceful failure path (Expectations #13): out-of-extent request must
        //    fail cleanly with a negative code, not crash or silently truncate.
        rc = ane_linear_kernel_eval(k, X_fp16.data(), Y_ane.data(), MAX_TOK + 1);
        check(rc < 0, "eval(tokens > max_tokens) returns negative (fallback trigger)");

        // 9. Free (Expectations #19)
        ane_linear_kernel_free(k);
        check(ane_linear_kernel_eval_count() == 2, "free did not evaluate ANE (counter frozen)");

        std::cout << "--------------------------------------------------------------------\n";
        if (g_failures == 0) {
            std::cout << "🚀 [ANE LINEAR KERNEL] SUCCESS: module verified standalone.\n";
            std::cout << "   Candidate for pipeline mount (Expectations #20 satisfied).\n";
            std::cout << "====================================================================\n";
            return 0;
        }
        std::cerr << "❌ [ANE LINEAR KERNEL] FAILURE: " << g_failures << " check(s) failed.\n";
        std::cout << "====================================================================\n";
        return 1;
    }
}
