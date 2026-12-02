// ==============================================================================
// ⚡️ ANE LINEAR KERNEL IMPLEMENTATION (ane_linear_kernel.mm)
// ==============================================================================
// Extracted verbatim (proven geometry) from tests/test_parity_bridge.mm, which
// PASSED the FP32 parity gate (max_abs_error 0.019 < 0.03) on Apple M5 Pro.
//
// Nothing here is "new math": the MIL program, the ANE weight container layout,
// the private-class call sequence and the 64-byte planar NCHW geometry are the
// exact ones the passing test used. This file only adds a lifecycle (compile /
// eval / free), an eval counter and an error surface.
//
// The GPU half of the parity test is deliberately NOT here: this module is the
// ANE building block the pipeline mounts. See ane_linear_kernel.h for contract.
// ==============================================================================

#include "ane_linear_kernel.h"

#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

#include <atomic>
#include <string>
#include <cstring>
#include <cstdlib>

// ------------------------------------------------------------------------------
// ANE evaluation QoS. 21 is the value the verified parity test used for both
// compile and evaluate; it maps to the private framework's default ANE QoS.
// Protocol constant, not a performance tunable (Expectations #14).
// ------------------------------------------------------------------------------
static constexpr unsigned int kANEQoS = 21;

// ------------------------------------------------------------------------------
// Process-wide telemetry / diagnostics
// ------------------------------------------------------------------------------
static std::atomic<uint64_t> g_ane_eval_count{0};
static std::string           g_last_error;

static inline void ane_set_error(const char *msg) {
    g_last_error = (msg ? msg : "");
}

uint64_t ane_linear_kernel_eval_count(void) {
    return g_ane_eval_count.load(std::memory_order_relaxed);
}

const char *ane_linear_kernel_last_error(void) {
    return g_last_error.c_str();
}

// ------------------------------------------------------------------------------
// Private framework class handles (resolved once)
// ------------------------------------------------------------------------------
static Class s_ANEDescClass   = nil; // _ANEInMemoryModelDescriptor
static Class s_ANEModelClass  = nil; // _ANEInMemoryModel
static Class s_ANERequestCls  = nil; // _ANERequest
static Class s_ANESurfaceCls  = nil; // _ANEIOSurfaceObject
static bool  s_framework_ok   = false;

static bool ane_ensure_framework(void) {
    if (s_framework_ok) return true;

    void *handle = dlopen(
        "/System/Library/PrivateFrameworks/AppleNeuralEngine.framework/AppleNeuralEngine",
        RTLD_NOW);
    if (!handle) {
        ane_set_error("dlopen(AppleNeuralEngine) failed");
        return false;
    }

    s_ANEDescClass  = NSClassFromString(@"_ANEInMemoryModelDescriptor");
    s_ANEModelClass = NSClassFromString(@"_ANEInMemoryModel");
    s_ANERequestCls = NSClassFromString(@"_ANERequest");
    s_ANESurfaceCls = NSClassFromString(@"_ANEIOSurfaceObject");

    if (!s_ANEDescClass || !s_ANEModelClass || !s_ANERequestCls || !s_ANESurfaceCls) {
        ane_set_error("ANE private classes unresolved");
        return false;
    }
    s_framework_ok = true;
    return true;
}

// ------------------------------------------------------------------------------
// Geometry / conversion helpers
// ------------------------------------------------------------------------------
static inline size_t ane_align64(size_t bytes) {
    return (bytes + 63) & ~static_cast<size_t>(63);
}

static inline float fp16_to_fp32(uint16_t h) {
    __fp16 f;
    memcpy(&f, &h, sizeof(h));
    return (float)f;
}

static inline uint16_t fp32_to_fp16(float f) {
    __fp16 h = (__fp16)f;
    uint16_t res;
    memcpy(&res, &h, sizeof(res));
    return res;
}

// ------------------------------------------------------------------------------
// MIL program: 1x1 convolution lowering of y = x * W^T
// Identical to the verified parity test (program 1.3 + coremlc buildInfo).
// ------------------------------------------------------------------------------
static NSString *ane_generate_linear_mil(int in_ch, int out_ch, int spatial_tokens) {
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

// ------------------------------------------------------------------------------
// ANE weight container blob (128-byte header + FP16 payload).
// Byte-for-byte the layout the verified parity test used.
// ------------------------------------------------------------------------------
static NSData *ane_build_weight_blob(const uint16_t *weights_fp16, int out_ch, int in_ch) {
    size_t count = (size_t)out_ch * in_ch;
    size_t wsize = count * sizeof(uint16_t);
    size_t total = 128 + wsize; // 128-byte data offset
    uint8_t *buf = (uint8_t *)calloc(total, 1);
    if (!buf) return nil;

    buf[0] = 0x01;
    buf[4] = 0x02;

    // Chunk header at offset 64
    buf[64] = 0xEF; buf[65] = 0xBE; buf[66] = 0xAD; buf[67] = 0xDE; // DEADBEAF magic
    buf[68] = 0x01;
    *(uint32_t *)(buf + 72) = (uint32_t)wsize; // data size
    *(uint32_t *)(buf + 80) = 128;             // data offset from file start

    memcpy(buf + 128, weights_fp16, wsize);
    return [NSData dataWithBytesNoCopy:buf length:total freeWhenDone:YES];
}

// ------------------------------------------------------------------------------
// Kernel handle
// ------------------------------------------------------------------------------
struct ANELinearKernel {
    int K = 0;
    int N = 0;
    int max_tokens = 0;

    void *model = nullptr;    // __bridge_retained _ANEInMemoryModel
    void *request = nullptr;  // __bridge_retained _ANERequest

    IOSurfaceRef in_surface = nullptr;
    IOSurfaceRef out_surface = nullptr;

    size_t in_row_bytes = 0;
    size_t out_row_bytes = 0;
    size_t in_total_bytes = 0;
    size_t out_total_bytes = 0;

    void *tmp_dir = nullptr;  // __bridge_retained NSString
};

// ------------------------------------------------------------------------------
// Compile
// ------------------------------------------------------------------------------
extern "C" ANELinearKernel *ane_linear_kernel_compile(int K, int N, int max_tokens,
                                                        const uint16_t *w_fp16) {
    if (!ane_ensure_framework()) return nullptr;
    if (K <= 0 || N <= 0 || max_tokens <= 0 || !w_fp16) {
        ane_set_error("invalid compile arguments");
        return nullptr;
    }

    @autoreleasepool {
        NSError *error = nil;

        // 1. MIL + weight blob
        NSString *milText = ane_generate_linear_mil(K, N, max_tokens);
        NSData *milData = [milText dataUsingEncoding:NSUTF8StringEncoding];
        NSData *weightBlob = ane_build_weight_blob(w_fp16, N, K);
        if (!milData || !weightBlob) {
            ane_set_error("MIL/weight blob construction failed");
            return nullptr;
        }

        // 2. Descriptor + in-memory model
        id desc = ((id(*)(Class, SEL, id, id, id))objc_msgSend)(
            s_ANEDescClass,
            @selector(modelWithMILText:weights:optionsPlist:),
            milData,
            @{@"@model_path/weights/weight.bin": @{@"offset": @0, @"data": weightBlob}},
            nil);
        if (!desc) {
            ane_set_error("_ANEInMemoryModelDescriptor creation failed");
            return nullptr;
        }

        id model = ((id(*)(Class, SEL, id))objc_msgSend)(
            s_ANEModelClass, @selector(inMemoryModelWithDescriptor:), desc);
        if (!model) {
            ane_set_error("_ANEInMemoryModel creation failed");
            return nullptr;
        }

        // 3. Materialize model.mil + weights/weight.bin on disk
        NSString *hexId = ((id(*)(id, SEL))objc_msgSend)(model, @selector(hexStringIdentifier));
        if (!hexId) {
            ane_set_error("hexStringIdentifier unavailable");
            return nullptr;
        }
        NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:hexId];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:[tmpDir stringByAppendingPathComponent:@"weights"]
            withIntermediateDirectories:YES attributes:nil error:nil];
        [milData writeToFile:[tmpDir stringByAppendingPathComponent:@"model.mil"] atomically:YES];
        [weightBlob writeToFile:[tmpDir stringByAppendingPathComponent:@"weights/weight.bin"] atomically:YES];

        // 4. Compile + load on ANE
        if (!((BOOL(*)(id, SEL, unsigned int, id, NSError **))objc_msgSend)(
                model, @selector(compileWithQoS:options:error:), kANEQoS, @{}, &error)) {
            ane_set_error([[NSString stringWithFormat:@"ANE compile failed: %@",
                            [error localizedDescription]] UTF8String]);
            return nullptr;
        }
        if (!((BOOL(*)(id, SEL, unsigned int, id, NSError **))objc_msgSend)(
                model, @selector(loadWithQoS:options:error:), kANEQoS, @{}, &error)) {
            ane_set_error([[NSString stringWithFormat:@"ANE load failed: %@",
                            [error localizedDescription]] UTF8String]);
            return nullptr;
        }

        // 5. Planar 4D NCHW IOSurfaces, 64-byte aligned row stride
        //    shape [1, C, 1, S] -> width = aligned(S*2 bytes), height = C
        size_t in_row_bytes  = ane_align64((size_t)max_tokens * sizeof(uint16_t));
        size_t out_row_bytes = ane_align64((size_t)max_tokens * sizeof(uint16_t));
        size_t in_total      = in_row_bytes * (size_t)K;
        size_t out_total     = out_row_bytes * (size_t)N;

        NSDictionary *inProps = @{
            (id)kIOSurfaceWidth:          @(in_row_bytes),
            (id)kIOSurfaceHeight:         @(K),
            (id)kIOSurfaceBytesPerElement:@1,
            (id)kIOSurfaceBytesPerRow:    @(in_row_bytes),
            (id)kIOSurfaceAllocSize:      @(in_total),
            (id)kIOSurfacePixelFormat:    @0
        };
        NSDictionary *outProps = @{
            (id)kIOSurfaceWidth:          @(out_row_bytes),
            (id)kIOSurfaceHeight:         @(N),
            (id)kIOSurfaceBytesPerElement:@1,
            (id)kIOSurfaceBytesPerRow:    @(out_row_bytes),
            (id)kIOSurfaceAllocSize:      @(out_total),
            (id)kIOSurfacePixelFormat:    @0
        };
        IOSurfaceRef ioIn  = IOSurfaceCreate((__bridge CFDictionaryRef)inProps);
        IOSurfaceRef ioOut = IOSurfaceCreate((__bridge CFDictionaryRef)outProps);
        if (!ioIn || !ioOut) {
            if (ioIn) CFRelease(ioIn);
            if (ioOut) CFRelease(ioOut);
            ane_set_error("IOSurfaceCreate failed");
            return nullptr;
        }

        // Zero the input surface once; eval() only overwrites the valid token
        // columns, so padding columns stay zero across every subsequent eval.
        IOSurfaceLock(ioIn, 0, NULL);
        memset(IOSurfaceGetBaseAddress(ioIn), 0, in_total);
        IOSurfaceUnlock(ioIn, 0, NULL);

        // 6. Bind request to the persistent surfaces
        id wIn  = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(
            s_ANESurfaceCls, @selector(objectWithIOSurface:), ioIn);
        id wOut = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(
            s_ANESurfaceCls, @selector(objectWithIOSurface:), ioOut);
        id req = ((id(*)(Class, SEL, id, id, id, id, id, id, id))objc_msgSend)(
            s_ANERequestCls,
            @selector(requestWithInputs:inputIndices:outputs:outputIndices:weightsBuffer:perfStats:procedureIndex:),
            @[wIn], @[@0], @[wOut], @[@0], nil, nil, @0);
        if (!req) {
            CFRelease(ioIn);
            CFRelease(ioOut);
            ane_set_error("_ANERequest creation failed");
            return nullptr;
        }

        // 7. Assemble handle
        ANELinearKernel *k = new (std::nothrow) ANELinearKernel();
        if (!k) {
            CFRelease(ioIn);
            CFRelease(ioOut);
            ane_set_error("host allocation failed");
            return nullptr;
        }
        k->K = K;
        k->N = N;
        k->max_tokens = max_tokens;
        k->model = (__bridge_retained void *)model;
        k->request = (__bridge_retained void *)req;
        k->in_surface = ioIn;
        k->out_surface = ioOut;
        k->in_row_bytes = in_row_bytes;
        k->out_row_bytes = out_row_bytes;
        k->in_total_bytes = in_total;
        k->out_total_bytes = out_total;
        k->tmp_dir = (__bridge_retained void *)tmpDir;

        g_last_error.clear();
        return k;
    }
}

// ------------------------------------------------------------------------------
// Eval
// ------------------------------------------------------------------------------
extern "C" int ane_linear_kernel_eval(ANELinearKernel *k, const uint16_t *x_fp16,
                                       uint16_t *y_fp16, int tokens) {
    if (!k || !x_fp16 || !y_fp16) {
        ane_set_error("null kernel/buffers");
        return -1;
    }
    if (tokens <= 0 || tokens > k->max_tokens) {
        ane_set_error("token count out of compiled extent");
        return -2;
    }

    @autoreleasepool {
        const int K = k->K;
        const int N = k->N;

        // 1. Pack row-major [tokens, K] -> planar NCHW [1, K, 1, max_tokens].
        //    Only valid token columns are written; padding columns remain zero
        //    (a linear op with no bias maps zero input to zero output).
        IOSurfaceLock(k->in_surface, 0, NULL);
        uint8_t *inBase = (uint8_t *)IOSurfaceGetBaseAddress(k->in_surface);
        if (!inBase) {
            IOSurfaceUnlock(k->in_surface, 0, NULL);
            ane_set_error("input surface base address null");
            return -3;
        }
        for (int c = 0; c < K; ++c) {
            uint16_t *channelRow = (uint16_t *)(inBase + (size_t)c * k->in_row_bytes);
            for (int s = 0; s < tokens; ++s) {
                channelRow[s] = x_fp16[(size_t)s * K + c];
            }
        }
        IOSurfaceUnlock(k->in_surface, 0, NULL);

        // 2. Evaluate on ANE
        id model = (__bridge id)k->model;
        id req   = (__bridge id)k->request;
        NSError *error = nil;
        BOOL ok = ((BOOL(*)(id, SEL, unsigned int, id, id, NSError **))objc_msgSend)(
            model, @selector(evaluateWithQoS:options:request:error:),
            kANEQoS, @{}, req, &error);
        if (!ok) {
            ane_set_error([[NSString stringWithFormat:@"ANE evaluate failed: %@",
                            [error localizedDescription]] UTF8String]);
            return -4;
        }

        // 3. Unpack planar NCHW [1, N, 1, max_tokens] -> row-major [tokens, N]
        IOSurfaceLock(k->out_surface, kIOSurfaceLockReadOnly, NULL);
        const uint8_t *outBase = (const uint8_t *)IOSurfaceGetBaseAddress(k->out_surface);
        if (!outBase) {
            IOSurfaceUnlock(k->out_surface, kIOSurfaceLockReadOnly, NULL);
            ane_set_error("output surface base address null");
            return -5;
        }
        for (int c = 0; c < N; ++c) {
            const uint16_t *channelRow = (const uint16_t *)(outBase + (size_t)c * k->out_row_bytes);
            for (int s = 0; s < tokens; ++s) {
                y_fp16[(size_t)s * N + c] = channelRow[s];
            }
        }
        IOSurfaceUnlock(k->out_surface, kIOSurfaceLockReadOnly, NULL);
    }

    g_ane_eval_count.fetch_add(1, std::memory_order_relaxed);
    return 0;
}

// ------------------------------------------------------------------------------
// Free — Expectations #19: release IOSurfaces, ANE objects and temp files.
// ------------------------------------------------------------------------------
extern "C" void ane_linear_kernel_free(ANELinearKernel *k) {
    if (!k) return;

    @autoreleasepool {
        // Drop the temp model directory created at compile time.
        if (k->tmp_dir) {
            NSString *tmpDir = (__bridge_transfer NSString *)k->tmp_dir;
            [[NSFileManager defaultManager] removeItemAtPath:tmpDir error:nil];
            k->tmp_dir = nullptr;
        }
        // ARC releases model/request at end of scope via __bridge_transfer.
        if (k->request) { id r = (__bridge_transfer id)k->request; (void)r; k->request = nullptr; }
        if (k->model)   { id m = (__bridge_transfer id)k->model;   (void)m; k->model = nullptr; }
    }

    if (k->in_surface)  { CFRelease(k->in_surface);  k->in_surface = nullptr; }
    if (k->out_surface) { CFRelease(k->out_surface); k->out_surface = nullptr; }

    delete k;
}

// Keep the fp16 helpers referenced even if a future build disables a path
// (avoids -Wunused-function churn without hiding real diagnostics).
static void ane_linear_kernel_unused_anchors(void) {
    (void)&fp16_to_fp32;
    (void)&fp32_to_fp16;
}
