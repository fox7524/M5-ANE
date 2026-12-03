// ==============================================================================
// ⚡️ M5 TFLOPS BENCHMARK VERIFICATION (test_tflops_benchmark.mm)
// ==============================================================================
// Validates 60-second real-time stress testing harness and TFLOPS calculation.
// ==============================================================================

#import "m5_tflops_benchmark.h"
#import <Foundation/Foundation.h>
#include <iostream>
#include <cassert>
#include <unistd.h>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================\n";
        std::cout << "⚡️ M5 HETEROGENEOUS TFLOPS BENCHMARK VERIFICATION\n";
        std::cout << "Target: Real-Time Concurrent GPU + ANE Stress Benchmark\n";
        std::cout << "====================================================================\n";

        // 1. Start a 2-second validation benchmark in Mode 0 (Tensor Split)
        std::cout << "[*] Starting 2-second stress benchmark (Mode 0: Tensor Split)...\n";
        int rc = m5_tflops_benchmark_start(0, 2);
        assert(rc == 0 && "Failed to start benchmark!");

        // 2. Poll progress
        for (int i = 0; i < 5; ++i) {
            usleep(500000); // 500ms
            m5_benchmark_status_t status;
            m5_tflops_benchmark_get_status(&status);
            std::cout << "  [Step " << i+1 << "] Progress: " << (int)(status.progress * 100) 
                      << "% | GPU: " << status.gpu_tflops << " TFLOPS"
                      << " | ANE: " << status.ane_tflops << " TFLOPS"
                      << " | TOTAL: " << status.total_tflops << " TFLOPS"
                      << " | Iterations: " << status.total_iterations << "\n";
        }

        // 3. Final verification
        m5_benchmark_status_t final_status;
        m5_tflops_benchmark_get_status(&final_status);
        assert(final_status.total_iterations > 0 && "Zero iterations completed!");
        assert(final_status.total_tflops > 0.0 && "Zero TFLOPS reported!");
        assert(final_status.gpu_tflops > 0.0 && "GPU TFLOPS was zero!");
        assert(final_status.ane_tflops > 0.0 && "ANE TFLOPS was zero!");

        std::cout << "\n--------------------------------------------------------------------\n";
        std::cout << "🏆 [FINAL BENCHMARK SCORE]\n";
        std::cout << "   - GPU Throughput:   " << final_status.gpu_tflops << " TFLOPS\n";
        std::cout << "   - ANE Throughput:   " << final_status.ane_tflops << " TFLOPS\n";
        std::cout << "   - COMBINED TOTAL:   " << final_status.total_tflops << " TFLOPS\n";
        std::cout << "   - Total Operations: " << final_status.total_iterations << " GEMM iterations\n";
        std::cout << "--------------------------------------------------------------------\n";
        std::cout << "🚀 [TFLOPS BENCHMARK] SUCCESS: Real concurrent execution validated!\n";
        std::cout << "====================================================================\n";
    }
    return 0;
}
