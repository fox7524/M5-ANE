// ==============================================================================
// ⚡️ M5 MLX NATIVE ANE BRIDGE IMPLEMENTATION (m5_mlx_ane.mm)
// ==============================================================================
// True Hardware Apple Neural Engine (_ANEInMemoryModel) implementation for MLX.
// Enforces 64-byte row-stride aligned Planar 4D NCHW ([1, C, 1, S]) geometry.
// Zero-Copy IOSurface mapping.
// ==============================================================================

#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#include "m5_mlx_ane.h"
#include "m5_telemetry_shm.h"
#include <atomic>
#include <chrono>
#include <iostream>
#include <unordered_map>
#include <mutex>

static std::atomic<uint64_t> g_ane_eval_count{0};
static std::atomic<double>   g_ane_total_us{0.0};
static std::atomic<bool>     g_ane_initialized{false};
static std::mutex            g_ane_model_mutex;

// Private Apple Neural Engine Classes
static Class s_ANEInMemDesc = nil;
static Class s_ANEInMemModel = nil;
static Class s_ANERequest = nil;
static Class s_ANEIOSurfaceObj = nil;

static inline size_t align64(size_t bytes) {
    return (bytes + 63) & ~63;
}

static inline void atomic_add_double(std::atomic<double>& target, double delta) {
    double current = target.load(std::memory_order_relaxed);
    while (!target.compare_exchange_weak(current, current + delta,
                                        std::memory_order_release,
                                        std::memory_order_relaxed));
}

// Generate MIL text for ANE 1x1 conv
static NSString *generate_linear_mil(int in_ch, int out_ch, int spatial_tokens) {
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

// Weight blob builder conforming to Apple Neural Engine container format
static NSData *build_ane_weight_blob(const uint16_t *weights_fp16, int out_ch, int in_ch) {
    size_t count = (size_t)out_ch * in_ch;
    size_t wsize = count * sizeof(uint16_t);
    size_t total = 128 + wsize;
    uint8_t *buf = (uint8_t*)calloc(total, 1);
    
    // File header
    buf[0] = 0x01;
    buf[4] = 0x02;
    
    // Chunk header (offset 64)
    buf[64] = 0xEF; buf[65] = 0xBE; buf[66] = 0xAD; buf[67] = 0xDE; // DEADBEAF magic
    buf[68] = 0x01;
    *(uint32_t*)(buf + 72) = (uint32_t)wsize;
    *(uint32_t*)(buf + 80) = 128;
    
    memcpy(buf + 128, weights_fp16, wsize);
    return [NSData dataWithBytesNoCopy:buf length:total freeWhenDone:YES];
}

// Cached compiled ANE In-Memory model
struct ANEModelCacheEntry {
    id inMemoryModel;
    int in_ch;
    int out_ch;
    int spatial;
};

static std::unordered_map<std::string, ANEModelCacheEntry> s_model_cache;

int m5_mlx_ane_init(void) {
    if (g_ane_initialized.load()) return 0;
    
    void *ane_lib = dlopen("/System/Library/PrivateFrameworks/AppleNeuralEngine.framework/AppleNeuralEngine", RTLD_NOW);
    if (!ane_lib) {
        NSLog(@"[M5 MLX-ANE] Failed to dlopen AppleNeuralEngine: %s", dlerror());
        return -1;
    }

    s_ANEInMemDesc = NSClassFromString(@"_ANEInMemoryModelDescriptor");
    s_ANEInMemModel = NSClassFromString(@"_ANEInMemoryModel");
    s_ANERequest = NSClassFromString(@"_ANERequest");
    s_ANEIOSurfaceObj = NSClassFromString(@"_ANEIOSurfaceObject");

    if (!s_ANEInMemDesc || !s_ANEInMemModel || !s_ANERequest || !s_ANEIOSurfaceObj) {
        NSLog(@"[M5 MLX-ANE] Failed to resolve ANE private runtime classes.");
        return -2;
    }

    NSLog(@"[M5 MLX-ANE] Initialized Native Apple Neural Engine (16-Core ANE) for MLX.");
    g_ane_initialized.store(true);
    return 0;
}

int m5_mlx_ane_linear_fp16(
    const uint16_t* in_fp16,
    size_t M,
    size_t K,
    const uint16_t* weight_fp16,
    size_t N,
    uint16_t* out_fp16
) {
    if (!in_fp16 || !weight_fp16 || !out_fp16) return -1;
    if (M == 0 || K == 0 || N == 0) return -2;

    if (!g_ane_initialized.load()) {
        int rc = m5_mlx_ane_init();
        if (rc != 0) return rc;
    }

    auto t0 = std::chrono::high_resolution_clock::now();

    @autoreleasepool {
        int in_ch = (int)K;
        int out_ch = (int)N;
        int spatial = (int)M;

        std::string key = std::to_string(in_ch) + "_" + std::to_string(out_ch) + "_" + std::to_string(spatial);
        id inMemoryModel = nil;

        {
            std::lock_guard<std::mutex> lock(g_ane_model_mutex);
            auto it = s_model_cache.find(key);
            if (it != s_model_cache.end()) {
                inMemoryModel = it->second.inMemoryModel;
            } else {
                NSString *milText = generate_linear_mil(in_ch, out_ch, spatial);
                NSData *milData = [milText dataUsingEncoding:NSUTF8StringEncoding];
                NSData *weightBlob = build_ane_weight_blob(weight_fp16, out_ch, in_ch);

                id desc = ((id(*)(Class, SEL, id, id, id))objc_msgSend)(
                    s_ANEInMemDesc,
                    @selector(modelWithMILText:weights:optionsPlist:),
                    milData,
                    @{@"@model_path/weights/weight.bin": @{@"offset": @0, @"data": weightBlob}},
                    nil
                );

                if (!desc) {
                    NSLog(@"[M5 MLX-ANE] Failed to create ANE model descriptor.");
                    return -3;
                }

                inMemoryModel = ((id(*)(Class, SEL, id))objc_msgSend)(
                    s_ANEInMemModel,
                    @selector(inMemoryModelWithDescriptor:),
                    desc
                );

                NSString *hexId = ((id(*)(id, SEL))objc_msgSend)(inMemoryModel, @selector(hexStringIdentifier));
                NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:hexId];
                NSFileManager *fm = [NSFileManager defaultManager];
                [fm createDirectoryAtPath:[tmpDir stringByAppendingPathComponent:@"weights"]
                    withIntermediateDirectories:YES attributes:nil error:nil];
                [milData writeToFile:[tmpDir stringByAppendingPathComponent:@"model.mil"] atomically:YES];
                [weightBlob writeToFile:[tmpDir stringByAppendingPathComponent:@"weights/weight.bin"] atomically:YES];

                NSError *err = nil;
                BOOL compiled = ((BOOL(*)(id, SEL, unsigned int, id, NSError**))objc_msgSend)(
                    inMemoryModel,
                    @selector(compileWithQoS:options:error:),
                    21,
                    @{},
                    &err
                );

                if (!compiled || err) {
                    NSLog(@"[M5 MLX-ANE] ANE compile failed: %@", err);
                    return -4;
                }

                BOOL loaded = ((BOOL(*)(id, SEL, unsigned int, id, NSError**))objc_msgSend)(
                    inMemoryModel,
                    @selector(loadWithQoS:options:error:),
                    21,
                    @{},
                    &err
                );

                if (!loaded || err) {
                    NSLog(@"[M5 MLX-ANE] ANE load failed: %@", err);
                    return -5;
                }

                s_model_cache[key] = {inMemoryModel, in_ch, out_ch, spatial};
            }
        }

        // 2. Allocate 64-byte row-stride aligned Planar IOSurface for ANE
        size_t rowStrideIn = align64(spatial * sizeof(uint16_t));
        size_t totalBytesIn = in_ch * rowStrideIn;

        NSDictionary *inProps = @{
            (id)kIOSurfaceWidth: @(spatial),
            (id)kIOSurfaceHeight: @(in_ch),
            (id)kIOSurfaceBytesPerElement: @(sizeof(uint16_t)),
            (id)kIOSurfaceBytesPerRow: @(rowStrideIn),
            (id)kIOSurfaceAllocSize: @(totalBytesIn),
            (id)kIOSurfacePixelFormat: @(0x32436134) // '2Ca4' 16-bit
        };

        IOSurfaceRef inSurface = IOSurfaceCreate((CFDictionaryRef)inProps);
        if (!inSurface) return -6;

        // Populate input surface in planar layout: channel c at offset c * rowStrideIn
        IOSurfaceLock(inSurface, 0, NULL);
        uint8_t *inBase = (uint8_t*)IOSurfaceGetBaseAddress(inSurface);
        for (int c = 0; c < in_ch; ++c) {
            uint16_t *row = (uint16_t*)(inBase + c * rowStrideIn);
            for (int s = 0; s < spatial; ++s) {
                // in_fp16 is row-major: [M, K] -> [s, c]
                row[s] = in_fp16[s * in_ch + c];
            }
        }
        IOSurfaceUnlock(inSurface, 0, NULL);

        // Output Surface
        size_t rowStrideOut = align64(spatial * sizeof(uint16_t));
        size_t totalBytesOut = out_ch * rowStrideOut;

        NSDictionary *outProps = @{
            (id)kIOSurfaceWidth: @(spatial),
            (id)kIOSurfaceHeight: @(out_ch),
            (id)kIOSurfaceBytesPerElement: @(sizeof(uint16_t)),
            (id)kIOSurfaceBytesPerRow: @(rowStrideOut),
            (id)kIOSurfaceAllocSize: @(totalBytesOut),
            (id)kIOSurfacePixelFormat: @(0x32436134)
        };

        IOSurfaceRef outSurface = IOSurfaceCreate((CFDictionaryRef)outProps);
        if (!outSurface) {
            CFRelease(inSurface);
            return -7;
        }

        id inObj = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(
            s_ANEIOSurfaceObj,
            @selector(objectWithIOSurface:),
            inSurface
        );
        id outObj = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(
            s_ANEIOSurfaceObj,
            @selector(objectWithIOSurface:),
            outSurface
        );

        id request = ((id(*)(Class, SEL, id, id, id, id, id, id, id))objc_msgSend)(
            s_ANERequest,
            @selector(requestWithInputs:inputIndices:outputs:outputIndices:weightsBuffer:perfStats:procedureIndex:),
            @[inObj],
            @[@0],
            @[outObj],
            @[@0],
            nil,
            nil,
            @0
        );

        NSError *evalErr = nil;
        BOOL success = ((BOOL(*)(id, SEL, unsigned int, id, id, NSError**))objc_msgSend)(
            inMemoryModel,
            @selector(evaluateWithQoS:options:request:error:),
            21,
            @{},
            request,
            &evalErr
        );

        if (!success || evalErr) {
            NSLog(@"[M5 MLX-ANE] ANE hardware evaluate failed: %@", evalErr);
            CFRelease(inSurface);
            CFRelease(outSurface);
            return -8;
        }

        // Readback from output surface: planar -> row-major [M, N]
        IOSurfaceLock(outSurface, kIOSurfaceLockReadOnly, NULL);
        const uint8_t *outBase = (const uint8_t*)IOSurfaceGetBaseAddress(outSurface);
        for (int c = 0; c < out_ch; ++c) {
            const uint16_t *row = (const uint16_t*)(outBase + c * rowStrideOut);
            for (int s = 0; s < spatial; ++s) {
                out_fp16[s * out_ch + c] = row[s];
            }
        }
        IOSurfaceUnlock(outSurface, kIOSurfaceLockReadOnly, NULL);

        CFRelease(inSurface);
        CFRelease(outSurface);
    }

    auto t1 = std::chrono::high_resolution_clock::now();
    double elapsed_us = std::chrono::duration<double, std::micro>(t1 - t0).count();

    g_ane_eval_count.fetch_add(1, std::memory_order_relaxed);
    atomic_add_double(g_ane_total_us, elapsed_us);

    double ane_mb = (double)((size_t)K * N * sizeof(uint16_t) + (size_t)M * K * sizeof(uint16_t)) / (1024.0 * 1024.0);
    m5_telemetry_record_tokens((uint64_t)M, elapsed_us, ane_mb, 0.0);
    m5_telemetry_set_idle();

    return 0;
}

void m5_mlx_ane_get_telemetry(uint64_t* out_eval_count, double* out_avg_us) {
    uint64_t count = g_ane_eval_count.load(std::memory_order_relaxed);
    if (out_eval_count) *out_eval_count = count;
    if (out_avg_us) {
        *out_avg_us = (count > 0) ? (g_ane_total_us.load(std::memory_order_relaxed) / count) : 0.0;
    }
}
