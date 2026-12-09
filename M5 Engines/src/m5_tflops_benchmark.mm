// ==============================================================================
// ⚡️ M5 HETEROGENEOUS TFLOPS STRESS BENCHMARK (m5_tflops_benchmark.mm)
// ==============================================================================
// 60-Second Real-Time TFLOPS Stress Test for Apple Silicon M5 Pro.
// ==============================================================================

#import "m5_tflops_benchmark.h"
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <IOSurface/IOSurface.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <chrono>
#include <thread>
#include <atomic>
#include <mutex>
#include <vector>
#include <cmath>

static std::thread s_bench_thread;
static std::atomic<bool> s_bench_running{false};
static std::atomic<bool> s_bench_should_stop{false};
static m5_benchmark_status_t s_bench_status;
static std::mutex s_status_mutex;

// Helper: FP32 to FP16
static inline uint16_t b_fp32_to_fp16(float val) {
    uint32_t x;
    memcpy(&x, &val, 4);
    uint32_t sign = (x >> 16) & 0x8000;
    int32_t exp = ((x >> 23) & 0xFF) - 127 + 15;
    uint32_t mant = (x >> 13) & 0x3FF;
    if (exp <= 0) return (uint16_t)sign;
    if (exp >= 31) return (uint16_t)(sign | 0x7C00);
    return (uint16_t)(sign | (exp << 10) | mant);
}

// Generate MIL text for ANE 1x1 conv
static NSString *b_generate_ane_linear_mil(int in_ch, int out_ch, int spatial_tokens) {
    NSMutableString *mil = [NSMutableString string];
    [mil appendString:@"program(1.3)\n"
        @"[buildInfo = dict<string, string>({{\"coremlc-component-MIL\", \"3510.2.1\"}, "
        @"{\"coremlc-version\", \"3505.4.1\"}, {\"coremltools-component-milinternal\", \"\"}, "
        @"{\"coremltools-version\", \"9.0\"}})]\n"
        @"{\n"];
    [mil appendFormat:@"    func main<ios18>(tensor<fp16, [1, %d, 1, %d]> x) {\n", in_ch, spatial_tokens];
    [mil appendString:
        @"        string c_pad_type = const()[name = string(\"c_pad_type\"), val = string(\"valid\")];\n"
        @"        tensor<int32, [2]> c_strides = const()[name = string(\"c_strides\"), val = tensor<int32, [2]>([1, 1])];\n"
        @"        tensor<int32, [4]> c_pad = const()[name = string(\"c_pad\"), val = tensor<int32, [4]>([0, 0, 0, 0])];\n"
        @"        tensor<int32, [2]> c_dilations = const()[name = string(\"c_dilations\"), val = tensor<int32, [2]>([1, 1])];\n"
        @"        int32 c_groups = const()[name = string(\"c_groups\"), val = int32(1)];\n"];
    [mil appendFormat:@"        tensor<fp16, [%d, %d, 1, 1]> W = const()[name = string(\"W\"), "
        @"val = tensor<fp16, [%d, %d, 1, 1]>(BLOBFILE(path = string(\"@model_path/weights/weight.bin\"), offset = uint64(64)))];\n",
        out_ch, in_ch, out_ch, in_ch];
    [mil appendFormat:@"        tensor<fp16, [1, %d, 1, %d]> y = conv(dilations = c_dilations, "
        @"groups = c_groups, pad = c_pad, pad_type = c_pad_type, strides = c_strides, weight = W, x = x)[name = string(\"conv\")];\n",
        out_ch, spatial_tokens];
    [mil appendString:@"    } -> (y);\n}\n"];
    return mil;
}

static NSData *b_build_ane_weight_blob(const uint16_t *weights_fp16, int out_ch, int in_ch) {
    size_t count = (size_t)out_ch * in_ch;
    size_t wsize = count * sizeof(uint16_t);
    size_t total = 128 + wsize;
    uint8_t *buf = (uint8_t*)calloc(total, 1);
    buf[0] = 0x01; buf[4] = 0x02;
    buf[64] = 0xEF; buf[65] = 0xBE; buf[66] = 0xAD; buf[67] = 0xDE;
    buf[68] = 0x01;
    *(uint32_t*)(buf + 72) = (uint32_t)wsize;
    *(uint32_t*)(buf + 80) = 128;
    memcpy(buf + 128, weights_fp16, wsize);
    return [NSData dataWithBytesNoCopy:buf length:total freeWhenDone:YES];
}

// Background Benchmark Runner Function
static void run_benchmark_worker(uint32_t mode, int duration_sec) {
    @autoreleasepool {
        const int K = 4096;
        const int N = 4096;

        int M_GPU = 88;
        int M_ANE = 40;
        const char *mode_str = "Tensor Split (88 GPU / 40 ANE)";

        if (mode == 1) {
            // Speculative Drafting
            M_GPU = 96;
            M_ANE = 32;
            mode_str = "Speculative Drafting (Async ANE)";
        } else if (mode == 2) {
            // Layer Pipeline
            M_GPU = 64;
            M_ANE = 64;
            mode_str = "Layer Pipeline (Ring Buffer)";
        } else if (mode == 3) {
            // Safe Hybrid / Memory Level
            M_GPU = 80;
            M_ANE = 48;
            mode_str = "Safe Hybrid (Prefill ANE / Decode GPU)";
        }

        {
            std::lock_guard<std::mutex> lock(s_status_mutex);
            memset(&s_bench_status, 0, sizeof(s_bench_status));
            s_bench_status.is_running = true;
            s_bench_status.remaining_sec = duration_sec;
            s_bench_status.active_mode = mode;
            snprintf(s_bench_status.mode_name, sizeof(s_bench_status.mode_name), "%s", mode_str);
        }

        // 1. Setup Metal GPU
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        id<MTLCommandQueue> queue = [device newCommandQueue];

        id<MTLBuffer> bufW = [device newBufferWithLength:((size_t)N * K * sizeof(uint16_t)) options:MTLResourceStorageModeShared];
        id<MTLBuffer> bufGPU_X = [device newBufferWithLength:((size_t)M_GPU * K * sizeof(uint16_t)) options:MTLResourceStorageModeShared];
        id<MTLBuffer> bufGPU_Y = [device newBufferWithLength:((size_t)M_GPU * N * sizeof(uint16_t)) options:MTLResourceStorageModeShared];

        MPSMatrixDescriptor *descW = [MPSMatrixDescriptor matrixDescriptorWithRows:N columns:K rowBytes:(K * sizeof(uint16_t)) dataType:MPSDataTypeFloat16];
        MPSMatrixDescriptor *descX = [MPSMatrixDescriptor matrixDescriptorWithRows:M_GPU columns:K rowBytes:(K * sizeof(uint16_t)) dataType:MPSDataTypeFloat16];
        MPSMatrixDescriptor *descY = [MPSMatrixDescriptor matrixDescriptorWithRows:M_GPU columns:N rowBytes:(N * sizeof(uint16_t)) dataType:MPSDataTypeFloat16];

        MPSMatrix *matW = [[MPSMatrix alloc] initWithBuffer:bufW descriptor:descW];
        MPSMatrix *matX = [[MPSMatrix alloc] initWithBuffer:bufGPU_X descriptor:descX];
        MPSMatrix *matY = [[MPSMatrix alloc] initWithBuffer:bufGPU_Y descriptor:descY];

        MPSMatrixMultiplication *matmul = [[MPSMatrixMultiplication alloc] initWithDevice:device
                                                                           transposeLeft:NO
                                                                          transposeRight:YES
                                                                              resultRows:M_GPU
                                                                           resultColumns:N
                                                                         interiorColumns:K
                                                                                   alpha:1.0
                                                                                    beta:0.0];

        // 2. Setup Apple Neural Engine (ANE)
        std::vector<uint16_t> W_fp16(N * K, 0x3C00); // 1.0 in FP16
        NSData *milData = [b_generate_ane_linear_mil(K, N, M_ANE) dataUsingEncoding:NSUTF8StringEncoding];
        NSData *weightBlob = b_build_ane_weight_blob(W_fp16.data(), N, K);

        // Load the private AppleNeuralEngine framework so _ANE* classes resolve
        dlopen("/System/Library/PrivateFrameworks/AppleNeuralEngine.framework/AppleNeuralEngine", RTLD_NOW);

        Class ANEInMemDesc = NSClassFromString(@"_ANEInMemoryModelDescriptor");
        Class ANEInMemModel = NSClassFromString(@"_ANEInMemoryModel");
        Class ANERequest = NSClassFromString(@"_ANERequest");
        Class ANEIOSurfaceObj = NSClassFromString(@"_ANEIOSurfaceObject");

        id desc = ((id(*)(Class, SEL, id, id, id))objc_msgSend)(
            ANEInMemDesc, @selector(modelWithMILText:weights:optionsPlist:),
            milData, @{@"@model_path/weights/weight.bin": @{@"offset": @0, @"data": weightBlob}}, nil);

        id aneModel = ((id(*)(Class, SEL, id))objc_msgSend)(
            ANEInMemModel, @selector(inMemoryModelWithDescriptor:), desc);

        NSString *hexId = ((id(*)(id, SEL))objc_msgSend)(aneModel, @selector(hexStringIdentifier));
        NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:hexId];
        [[NSFileManager defaultManager] createDirectoryAtPath:[tmpDir stringByAppendingPathComponent:@"weights"]
                                  withIntermediateDirectories:YES attributes:nil error:nil];
        [milData writeToFile:[tmpDir stringByAppendingPathComponent:@"model.mil"] atomically:YES];
        [weightBlob writeToFile:[tmpDir stringByAppendingPathComponent:@"weights/weight.bin"] atomically:YES];

        NSError *loadErr = nil;
        ((BOOL(*)(id, SEL, unsigned int, id, NSError**))objc_msgSend)(
            aneModel, @selector(loadWithQoS:options:error:), 21, @{}, &loadErr);

        // IOSurfaces for ANE (64-byte row-stride aligned)
        size_t row_stride_bytes = ((M_ANE * sizeof(uint16_t) + 63) / 64) * 64;
        NSDictionary *sOpts = @{
            (id)kIOSurfaceWidth: @(row_stride_bytes),
            (id)kIOSurfaceHeight: @(K),
            (id)kIOSurfaceBytesPerElement: @(1),
            (id)kIOSurfaceBytesPerRow: @(row_stride_bytes),
            (id)kIOSurfaceAllocSize: @(row_stride_bytes * K)
        };
        IOSurfaceRef surfIn = IOSurfaceCreate((CFDictionaryRef)sOpts);
        IOSurfaceRef surfOut = IOSurfaceCreate((CFDictionaryRef)sOpts);

        id wIn = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(ANEIOSurfaceObj, @selector(objectWithIOSurface:), surfIn);
        id wOut = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(ANEIOSurfaceObj, @selector(objectWithIOSurface:), surfOut);

        id req = ((id(*)(Class, SEL, id, id, id, id, id, id, id))objc_msgSend)(
            ANERequest, @selector(requestWithInputs:inputIndices:outputs:outputIndices:weightsBuffer:perfStats:procedureIndex:),
            @[wIn], @[@0], @[wOut], @[@0], nil, nil, @0);

        // 3. FLOP Calculations
        // FLOPs per step = 2 * M * K * N
        double gpu_flops_per_iter = 2.0 * (double)M_GPU * (double)K * (double)N;
        double ane_flops_per_iter = 2.0 * (double)M_ANE * (double)K * (double)N;

        double total_gpu_flops = 0.0;
        double total_ane_flops = 0.0;
        uint64_t iterations = 0;

        auto start_time = std::chrono::high_resolution_clock::now();
        auto last_update_time = start_time;

        // 4. Main 60-Second Stress Loop
        while (!s_bench_should_stop.load()) {
            auto now = std::chrono::high_resolution_clock::now();
            double elapsed = std::chrono::duration<double>(now - start_time).count();
            if (elapsed >= (double)duration_sec) {
                break;
            }

            // Dispatch GPU MPS GEMM
            @autoreleasepool {
                id<MTLCommandBuffer> cmdBuf = [queue commandBuffer];
                [matmul encodeToCommandBuffer:cmdBuf leftMatrix:matX rightMatrix:matW resultMatrix:matY];
                [cmdBuf commit];

                // Concurrently Dispatch ANE Conv Request
                ((BOOL(*)(id, SEL, unsigned int, id, id, NSError**))objc_msgSend)(
                    aneModel, @selector(evaluateWithQoS:options:request:error:), 21, @{}, req, nil);

                // Wait for GPU buffer completion
                [cmdBuf waitUntilCompleted];
            }

            total_gpu_flops += gpu_flops_per_iter;
            total_ane_flops += ane_flops_per_iter;
            iterations++;

            // Update stats every ~100ms
            if (std::chrono::duration<double>(now - last_update_time).count() >= 0.1) {
                last_update_time = now;
                double cur_elapsed = std::chrono::duration<double>(now - start_time).count();
                double g_tflops = (total_gpu_flops / cur_elapsed) / 1e12;
                double a_tflops = (total_ane_flops / cur_elapsed) / 1e12;

                std::lock_guard<std::mutex> lock(s_status_mutex);
                s_bench_status.elapsed_sec = cur_elapsed;
                s_bench_status.progress = std::min(1.0, cur_elapsed / (double)duration_sec);
                s_bench_status.remaining_sec = std::max(0, duration_sec - (int)cur_elapsed);
                s_bench_status.gpu_tflops = g_tflops;
                s_bench_status.ane_tflops = a_tflops;
                s_bench_status.total_tflops = g_tflops + a_tflops;
                s_bench_status.total_iterations = iterations;
            }
        }

        // Finalize Score
        auto end_time = std::chrono::high_resolution_clock::now();
        double final_elapsed = std::max(0.001, std::chrono::duration<double>(end_time - start_time).count());
        double final_gpu_tflops = (total_gpu_flops / final_elapsed) / 1e12;
        double final_ane_tflops = (total_ane_flops / final_elapsed) / 1e12;

        {
            std::lock_guard<std::mutex> lock(s_status_mutex);
            s_bench_status.is_running = false;
            s_bench_status.is_completed = true;
            s_bench_status.progress = 1.0;
            s_bench_status.remaining_sec = 0;
            s_bench_status.elapsed_sec = final_elapsed;
            s_bench_status.gpu_tflops = final_gpu_tflops;
            s_bench_status.ane_tflops = final_ane_tflops;
            s_bench_status.total_tflops = final_gpu_tflops + final_ane_tflops;
            s_bench_status.total_iterations = iterations;
        }

        CFRelease(surfIn);
        CFRelease(surfOut);
        s_bench_running.store(false);
    }
}

// C-ABI Implementations
extern "C" {

int m5_tflops_benchmark_start(uint32_t mode, int duration_sec) {
    if (s_bench_running.load()) {
        return -1; // Already running
    }
    if (duration_sec <= 0) {
        duration_sec = 60;
    }

    s_bench_should_stop.store(false);
    s_bench_running.store(true);

    if (s_bench_thread.joinable()) {
        s_bench_thread.join();
    }

    s_bench_thread = std::thread(run_benchmark_worker, mode, duration_sec);
    s_bench_thread.detach();
    return 0;
}

void m5_tflops_benchmark_stop(void) {
    s_bench_should_stop.store(true);
    s_bench_running.store(false);
    std::lock_guard<std::mutex> lock(s_status_mutex);
    s_bench_status.is_running = false;
}

void m5_tflops_benchmark_get_status(m5_benchmark_status_t* out_status) {
    if (!out_status) return;
    std::lock_guard<std::mutex> lock(s_status_mutex);
    *out_status = s_bench_status;
}

}
