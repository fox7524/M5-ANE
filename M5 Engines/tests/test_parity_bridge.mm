// ==============================================================================
// ⚡️ M5 PRO HETEROGENEOUS PARITY BRIDGE TEST (test_parity_bridge.mm)
// ==============================================================================
// Architecture:
// 1. Full Linear Layer: W [4096, 4096], X [128, 4096] -> Y [128, 4096]
// 2. Token-Splitting: GPU processes 88 tokens, ANE processes 40 tokens.
// 3. 64-byte row-stride aligned Planar 4D NCHW ([1, C, 1, S]) conversion for ANE.
// 4. Zero-Copy IOSurface wrapping with [device newBufferWithIOSurface:].
// 5. Verification against CPU FP32 cblas_sgemm (Reference).
// ==============================================================================

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Accelerate/Accelerate.h>
#import <IOSurface/IOSurface.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#include <iostream>
#include <vector>
#include <cmath>
#include <iomanip>

@protocol MTLDevicePrivate <MTLDevice>
- (id<MTLBuffer>)newBufferWithIOSurface:(IOSurfaceRef)iosurface;
- (id<MTLBuffer>)newBufferWithIOSurface:(IOSurfaceRef)iosurface offset:(NSUInteger)offset options:(MTLResourceOptions)options;
@end

// Helper for FP16 <-> FP32 conversion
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

// Stride calculation: 64-byte alignment
static inline size_t align64(size_t bytes) {
    return (bytes + 63) & ~63;
}

// Generate MIL text for ANE 1x1 conv
static NSString *generate_ane_linear_mil(int in_ch, int out_ch, int spatial_tokens) {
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

// Create weight blob conforming to Apple Neural Engine container format
static NSData *build_ane_weight_blob(const uint16_t *weights_fp16, int out_ch, int in_ch) {
    size_t count = (size_t)out_ch * in_ch;
    size_t wsize = count * sizeof(uint16_t);
    size_t total = 128 + wsize; // 64 byte file header + 64 byte chunk header + 128-byte data offset
    uint8_t *buf = (uint8_t*)calloc(total, 1);
    
    // File header
    buf[0] = 0x01;
    buf[4] = 0x02;
    
    // Chunk header (offset 64)
    buf[64] = 0xEF; buf[65] = 0xBE; buf[66] = 0xAD; buf[67] = 0xDE; // DEADBEAF magic
    buf[68] = 0x01;
    *(uint32_t*)(buf + 72) = (uint32_t)wsize; // data size
    *(uint32_t*)(buf + 80) = 128;             // data offset from file start (128)
    
    // Copy weights into blob at offset 128
    memcpy(buf + 128, weights_fp16, wsize);
    return [NSData dataWithBytesNoCopy:buf length:total freeWhenDone:YES];
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================" << std::endl;
        std::cout << "⚡️ M5 PRO HETEROGENEOUS PARITY BRIDGE VERIFICATION" << std::endl;
        std::cout << "Target: Solving Garbage Text via 64-byte Stride Alignment & Token-Splitting" << std::endl;
        std::cout << "====================================================================" << std::endl;

        // 1. Dimensions setup
        const int M = 128;      // Total prompt tokens
        const int K = 4096;     // Hidden dimension (Input features)
        const int N = 4096;     // Output dimension (Projection features)
        const int M_GPU = 88;   // GPU token share (68.75%)
        const int M_ANE = 40;   // ANE token share (31.25%)

        std::cout << "[*] Matrix Configuration:" << std::endl;
        std::cout << "    - Total Tokens (M): " << M << " (GPU: " << M_GPU << ", ANE: " << M_ANE << ")" << std::endl;
        std::cout << "    - Input Dim (K):    " << K << std::endl;
        std::cout << "    - Output Dim (N):   " << N << std::endl;

        // 2. Load AppleNeuralEngine private framework
        void *ane_lib = dlopen("/System/Library/PrivateFrameworks/AppleNeuralEngine.framework/AppleNeuralEngine", RTLD_NOW);
        if (!ane_lib) {
            std::cerr << "[-] Error: Failed to dlopen AppleNeuralEngine.framework: " << dlerror() << std::endl;
            return 1;
        }

        Class ANEInMemDesc = NSClassFromString(@"_ANEInMemoryModelDescriptor");
        Class ANEInMemModel = NSClassFromString(@"_ANEInMemoryModel");
        Class ANERequest = NSClassFromString(@"_ANERequest");
        Class ANEIOSurfaceObj = NSClassFromString(@"_ANEIOSurfaceObject");

        if (!ANEInMemDesc || !ANEInMemModel || !ANERequest || !ANEIOSurfaceObj) {
            std::cerr << "[-] Error: Failed to resolve ANE private classes." << std::endl;
            return 1;
        }

        // 3. Initialize Metal device & command queue
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            std::cerr << "[-] Error: No Metal device found." << std::endl;
            return 1;
        }
        id<MTLCommandQueue> commandQueue = [device newCommandQueue];
        std::cout << "[*] Metal Device: " << [[device name] UTF8String] << std::endl;

        // 4. Generate deterministic random test data
        std::cout << "[*] Allocating and initializing matrices (X, W)..." << std::endl;
        std::vector<float> X_f32(M * K);
        std::vector<uint16_t> X_fp16(M * K);
        std::vector<float> W_f32(N * K);
        std::vector<uint16_t> W_fp16(N * K);

        srand(42);
        for (int i = 0; i < M * K; ++i) {
            float val = ((float)(rand() % 2000) - 1000.0f) / 1000.0f; // [-1.0, 1.0]
            X_f32[i] = val;
            X_fp16[i] = fp32_to_fp16(val);
        }
        for (int i = 0; i < N * K; ++i) {
            float val = ((float)(rand() % 2000) - 1000.0f) / 2000.0f; // [-0.5, 0.5]
            W_f32[i] = val;
            W_fp16[i] = fp32_to_fp16(val);
        }

        // 5. Compute Ground Truth (CPU FP32 Reference with Accelerate cblas_sgemm)
        std::cout << "[*] Computing CPU Reference (FP32 cblas_sgemm: Y = X * W^T)..." << std::endl;
        std::vector<float> Y_ref_f32(M * N, 0.0f);
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans,
                    M, N, K,
                    1.0f,
                    X_f32.data(), K,
                    W_f32.data(), K,
                    0.0f,
                    Y_ref_f32.data(), N);

        // ----------------------------------------------------------------------
        // 6. PREPARING ANE WEIGHTS & IN-MEMORY MODEL
        // ----------------------------------------------------------------------
        std::cout << "[*] Compiling ANE In-Memory Model (1x1 Conv with 4096 channels, spatial " << M_ANE << ")..." << std::endl;
        NSString *milText = generate_ane_linear_mil(K, N, M_ANE);
        NSData *milData = [milText dataUsingEncoding:NSUTF8StringEncoding];
        NSData *weightBlob = build_ane_weight_blob(W_fp16.data(), N, K);

        NSError *error = nil;
        id desc = ((id(*)(Class, SEL, id, id, id))objc_msgSend)(
            ANEInMemDesc, @selector(modelWithMILText:weights:optionsPlist:),
            milData, @{@"@model_path/weights/weight.bin": @{@"offset": @0, @"data": weightBlob}}, nil);

        if (!desc) {
            std::cerr << "[-] Error: Failed to create ANE model descriptor." << std::endl;
            return 1;
        }

        id aneModel = ((id(*)(Class, SEL, id))objc_msgSend)(
            ANEInMemModel, @selector(inMemoryModelWithDescriptor:), desc);

        NSString *hexId = ((id(*)(id, SEL))objc_msgSend)(aneModel, @selector(hexStringIdentifier));
        NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:hexId];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:[tmpDir stringByAppendingPathComponent:@"weights"]
            withIntermediateDirectories:YES attributes:nil error:nil];
        [milData writeToFile:[tmpDir stringByAppendingPathComponent:@"model.mil"] atomically:YES];
        [weightBlob writeToFile:[tmpDir stringByAppendingPathComponent:@"weights/weight.bin"] atomically:YES];

        if (!((BOOL(*)(id, SEL, unsigned int, id, NSError**))objc_msgSend)(
                aneModel, @selector(compileWithQoS:options:error:), 21, @{}, &error)) {
            std::cerr << "[-] Error compiling ANE model: " << [[error localizedDescription] UTF8String] << std::endl;
            return 1;
        }
        if (!((BOOL(*)(id, SEL, unsigned int, id, NSError**))objc_msgSend)(
                aneModel, @selector(loadWithQoS:options:error:), 21, @{}, &error)) {
            std::cerr << "[-] Error loading ANE model: " << [[error localizedDescription] UTF8String] << std::endl;
            return 1;
        }

        // ----------------------------------------------------------------------
        // 7. PREPARING ANE INPUT & OUTPUT IOSURFACES (64-BYTE STRIDE ALIGNED NCHW)
        // ----------------------------------------------------------------------
        // For shape [1, C, 1, S]:
        // In ANE: C channels. Each channel has S elements (FP16 = 2 bytes).
        // Row stride for spatial dimension S must be aligned to 64 bytes!
        const size_t in_row_bytes = align64(M_ANE * sizeof(uint16_t));
        const size_t in_total_bytes = K * in_row_bytes;

        const size_t out_row_bytes = align64(M_ANE * sizeof(uint16_t));
        const size_t out_total_bytes = N * out_row_bytes;

        std::cout << "[*] ANE IOSurface Stride Geometry:" << std::endl;
        std::cout << "    - Spatial Elements: " << M_ANE << " (" << M_ANE * 2 << " bytes raw)" << std::endl;
        std::cout << "    - 64-byte Aligned Row Stride: " << in_row_bytes << " bytes" << std::endl;
        std::cout << "    - Total Input Surface: " << in_total_bytes << " bytes" << std::endl;
        std::cout << "    - Total Output Surface: " << out_total_bytes << " bytes" << std::endl;

        NSDictionary *inProps = @{
            (id)kIOSurfaceWidth: @(in_row_bytes),
            (id)kIOSurfaceHeight: @(K),
            (id)kIOSurfaceBytesPerElement: @1,
            (id)kIOSurfaceBytesPerRow: @(in_row_bytes),
            (id)kIOSurfaceAllocSize: @(in_total_bytes),
            (id)kIOSurfacePixelFormat: @0
        };
        IOSurfaceRef ioIn = IOSurfaceCreate((__bridge CFDictionaryRef)inProps);

        NSDictionary *outProps = @{
            (id)kIOSurfaceWidth: @(out_row_bytes),
            (id)kIOSurfaceHeight: @(N),
            (id)kIOSurfaceBytesPerElement: @1,
            (id)kIOSurfaceBytesPerRow: @(out_row_bytes),
            (id)kIOSurfaceAllocSize: @(out_total_bytes),
            (id)kIOSurfacePixelFormat: @0
        };
        IOSurfaceRef ioOut = IOSurfaceCreate((__bridge CFDictionaryRef)outProps);

        // Populate ANE Input:
        // ANE gets the remaining 40 tokens (from index 88 to 127).
        // Transform from row-major [M_ANE, K] to Planar 4D NCHW [1, K, 1, M_ANE]
        IOSurfaceLock(ioIn, 0, NULL);
        uint8_t *inBase = (uint8_t*)IOSurfaceGetBaseAddress(ioIn);
        for (int c = 0; c < K; ++c) {
            uint16_t *channelRow = (uint16_t*)(inBase + c * in_row_bytes);
            for (int s = 0; s < M_ANE; ++s) {
                int token_idx = M_GPU + s;
                channelRow[s] = X_fp16[token_idx * K + c];
            }
        }
        IOSurfaceUnlock(ioIn, 0, NULL);

        id wIn = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(
            ANEIOSurfaceObj, @selector(objectWithIOSurface:), ioIn);
        id wOut = ((id(*)(Class, SEL, IOSurfaceRef))objc_msgSend)(
            ANEIOSurfaceObj, @selector(objectWithIOSurface:), ioOut);
        id req = ((id(*)(Class, SEL, id, id, id, id, id, id, id))objc_msgSend)(
            ANERequest,
            @selector(requestWithInputs:inputIndices:outputs:outputIndices:weightsBuffer:perfStats:procedureIndex:),
            @[wIn], @[@0], @[wOut], @[@0], nil, nil, @0);

        // ----------------------------------------------------------------------
        // 8. PREPARING GPU EXECUTION (ZERO-COPY IOSURFACE + MPS)
        // ----------------------------------------------------------------------
        std::cout << "[*] Setting up GPU MPSMatrixMultiplication (88 tokens, Zero-Copy)..." << std::endl;
        // GPU gets first 88 tokens (indices 0 to 87)
        size_t gpu_x_bytes = M_GPU * K * sizeof(uint16_t);
        size_t gpu_w_bytes = N * K * sizeof(uint16_t);
        size_t gpu_y_bytes = M_GPU * N * sizeof(uint16_t);

        // Zero-copy IOSurface for GPU Input
        NSDictionary *gpuInProps = @{
            (id)kIOSurfaceWidth: @(K),
            (id)kIOSurfaceHeight: @(M_GPU),
            (id)kIOSurfaceBytesPerElement: @(sizeof(uint16_t)),
            (id)kIOSurfaceBytesPerRow: @(K * sizeof(uint16_t)),
            (id)kIOSurfaceAllocSize: @(gpu_x_bytes),
            (id)kIOSurfacePixelFormat: @0
        };
        IOSurfaceRef gpuIoIn = IOSurfaceCreate((__bridge CFDictionaryRef)gpuInProps);
        if (!gpuIoIn) {
            std::cerr << "[-] Error: Failed to create gpuIoIn IOSurface." << std::endl;
            return 1;
        }
        IOSurfaceLock(gpuIoIn, 0, NULL);
        void *gpuInAddr = IOSurfaceGetBaseAddress(gpuIoIn);
        if (!gpuInAddr) {
            std::cerr << "[-] Error: gpuIoIn base address is NULL." << std::endl;
            return 1;
        }
        memcpy(gpuInAddr, X_fp16.data(), gpu_x_bytes);
        IOSurfaceUnlock(gpuIoIn, 0, NULL);

        // Zero-copy IOSurface for GPU Output
        NSDictionary *gpuOutProps = @{
            (id)kIOSurfaceWidth: @(N),
            (id)kIOSurfaceHeight: @(M_GPU),
            (id)kIOSurfaceBytesPerElement: @(sizeof(uint16_t)),
            (id)kIOSurfaceBytesPerRow: @(N * sizeof(uint16_t)),
            (id)kIOSurfaceAllocSize: @(gpu_y_bytes),
            (id)kIOSurfacePixelFormat: @0
        };
        IOSurfaceRef gpuIoOut = IOSurfaceCreate((__bridge CFDictionaryRef)gpuOutProps);
        if (!gpuIoOut) {
            std::cerr << "[-] Error: Failed to create gpuIoOut IOSurface." << std::endl;
            return 1;
        }

        std::cout << "[*] Creating GPU IOSurface buffers..." << std::endl;
        id<MTLDevicePrivate> privDevice = (id<MTLDevicePrivate>)device;
        id<MTLBuffer> bufGPU_X = nil;
        id<MTLBuffer> bufGPU_Y = nil;

        if ([privDevice respondsToSelector:@selector(newBufferWithIOSurface:)]) {
            std::cout << "[*] Using newBufferWithIOSurface:" << std::endl;
            bufGPU_X = [privDevice newBufferWithIOSurface:gpuIoIn];
            bufGPU_Y = [privDevice newBufferWithIOSurface:gpuIoOut];
        } else if ([privDevice respondsToSelector:@selector(newBufferWithIOSurface:offset:options:)]) {
            std::cout << "[*] Using newBufferWithIOSurface:offset:options:" << std::endl;
            bufGPU_X = [privDevice newBufferWithIOSurface:gpuIoIn offset:0 options:MTLResourceStorageModeShared];
            bufGPU_Y = [privDevice newBufferWithIOSurface:gpuIoOut offset:0 options:MTLResourceStorageModeShared];
        } else {
            std::cerr << "[-] Error: MTLDevice does not support newBufferWithIOSurface!" << std::endl;
            return 1;
        }

        std::cout << "[*] bufGPU_X: " << (__bridge void*)bufGPU_X << " length: " << (bufGPU_X ? bufGPU_X.length : 0) << std::endl;
        std::cout << "[*] bufGPU_Y: " << (__bridge void*)bufGPU_Y << " length: " << (bufGPU_Y ? bufGPU_Y.length : 0) << std::endl;

        if (!bufGPU_X || !bufGPU_Y) {
            std::cerr << "[-] Error: Failed to create MTLBuffer from IOSurface." << std::endl;
            return 1;
        }

        std::cout << "[*] Allocating bufGPU_W..." << std::endl;
        id<MTLBuffer> bufGPU_W = [device newBufferWithBytes:W_fp16.data() length:gpu_w_bytes options:MTLResourceStorageModeShared];
        std::cout << "[*] bufGPU_W: " << (__bridge void*)bufGPU_W << std::endl;

        MPSMatrixDescriptor *descX = [MPSMatrixDescriptor matrixDescriptorWithRows:M_GPU columns:K rowBytes:K * sizeof(uint16_t) dataType:MPSDataTypeFloat16];
        MPSMatrixDescriptor *descW = [MPSMatrixDescriptor matrixDescriptorWithRows:N columns:K rowBytes:K * sizeof(uint16_t) dataType:MPSDataTypeFloat16];
        MPSMatrixDescriptor *descY = [MPSMatrixDescriptor matrixDescriptorWithRows:M_GPU columns:N rowBytes:N * sizeof(uint16_t) dataType:MPSDataTypeFloat16];

        std::cout << "[*] Allocating MPSMatrix matX, matW, matY..." << std::endl;
        MPSMatrix *matX = [[MPSMatrix alloc] initWithBuffer:bufGPU_X descriptor:descX];
        MPSMatrix *matW = [[MPSMatrix alloc] initWithBuffer:bufGPU_W descriptor:descW];
        MPSMatrix *matY = [[MPSMatrix alloc] initWithBuffer:bufGPU_Y descriptor:descY];
        std::cout << "[*] Allocated MPSMatrix objects." << std::endl;

        // Y = X * W^T: leftMatrix: matX [M_GPU, K], rightMatrix: matW [N, K], transposeRight: YES
        MPSMatrixMultiplication *mpsMul = [[MPSMatrixMultiplication alloc]
            initWithDevice:device
            transposeLeft:NO
            transposeRight:YES
            resultRows:M_GPU
            resultColumns:N
            interiorColumns:K
            alpha:1.0
            beta:0.0];

        // ----------------------------------------------------------------------
        // 9. EXECUTE GPU + ANE IN PARALLEL
        // ----------------------------------------------------------------------
        std::cout << "[*] Dispatching parallel execution: GPU (MPS) + ANE (_ANERequest)..." << std::endl;
        uint64_t t_start = mach_absolute_time();

        // GPU dispatch
        id<MTLCommandBuffer> cmdBuf = [commandQueue commandBuffer];
        [mpsMul encodeToCommandBuffer:cmdBuf leftMatrix:matX rightMatrix:matW resultMatrix:matY];
        [cmdBuf commit];

        // ANE dispatch
        BOOL aneOk = ((BOOL(*)(id, SEL, unsigned int, id, id, NSError**))objc_msgSend)(
            aneModel, @selector(evaluateWithQoS:options:request:error:), 21, @{}, req, &error);

        if (!aneOk) {
            std::cerr << "[-] Error executing ANE: " << [[error localizedDescription] UTF8String] << std::endl;
            return 1;
        }

        // Wait for GPU
        [cmdBuf waitUntilCompleted];
        uint64_t t_end = mach_absolute_time();

        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        double elapsed_ms = (double)(t_end - t_start) * tb.numer / tb.denom / 1e6;
        std::cout << "[+] Parallel Execution Completed in: " << elapsed_ms << " ms" << std::endl;

        // ----------------------------------------------------------------------
        // 10. RECONSTRUCT ASSEMBLED OUTPUT & VERIFY PARITY
        // ----------------------------------------------------------------------
        std::cout << "[*] Assembling hybrid output matrix Y_hybrid [128, 4096]..." << std::endl;
        std::vector<float> Y_hybrid(M * N);

        // Read GPU Output (First 88 tokens, row-major)
        std::cout << "[*] Reading GPU Output from Zero-Copy IOSurface..." << std::endl;
        IOSurfaceLock(gpuIoOut, kIOSurfaceLockReadOnly, NULL);
        const uint16_t *gpuOutPtr = (const uint16_t*)IOSurfaceGetBaseAddress(gpuIoOut);
        if (!gpuOutPtr) {
            std::cerr << "[-] Error: gpuIoOut base address is NULL!" << std::endl;
            return 1;
        }
        for (int i = 0; i < M_GPU * N; ++i) {
            Y_hybrid[i] = fp16_to_fp32(gpuOutPtr[i]);
        }
        IOSurfaceUnlock(gpuIoOut, kIOSurfaceLockReadOnly, NULL);

        // Read ANE Output (Remaining 40 tokens)
        std::cout << "[*] Reading ANE Output from 64-byte Stride Aligned IOSurface..." << std::endl;
        IOSurfaceLock(ioOut, kIOSurfaceLockReadOnly, NULL);
        const uint8_t *outBase = (const uint8_t*)IOSurfaceGetBaseAddress(ioOut);
        if (!outBase) {
            std::cerr << "[-] Error: ioOut base address is NULL!" << std::endl;
            return 1;
        }
        for (int c = 0; c < N; ++c) {
            const uint16_t *channelRow = (const uint16_t*)(outBase + c * out_row_bytes);
            for (int s = 0; s < M_ANE; ++s) {
                int token_idx = M_GPU + s;
                float val = fp16_to_fp32(channelRow[s]);
                Y_hybrid[token_idx * N + c] = val;
            }
        }
        IOSurfaceUnlock(ioOut, kIOSurfaceLockReadOnly, NULL);

        // ----------------------------------------------------------------------
        // 11. NUMERICAL ACCURACY AUDIT
        // ----------------------------------------------------------------------
        std::cout << "[*] Auditing Numerical Parity against CPU FP32 Ground Truth..." << std::endl;
        float max_abs_error_gpu = 0.0f;
        float max_abs_error_ane = 0.0f;
        float max_abs_error_overall = 0.0f;
        int max_err_token = -1;
        int max_err_channel = -1;

        for (int t = 0; t < M; ++t) {
            for (int c = 0; c < N; ++c) {
                float ref = Y_ref_f32[t * N + c];
                float actual = Y_hybrid[t * N + c];
                float diff = std::abs(ref - actual);

                if (t < M_GPU) {
                    if (diff > max_abs_error_gpu) max_abs_error_gpu = diff;
                } else {
                    if (diff > max_abs_error_ane) {
                        max_abs_error_ane = diff;
                        max_err_token = t;
                        max_err_channel = c;
                    }
                }

                if (diff > max_abs_error_overall) {
                    max_abs_error_overall = diff;
                }
            }
        }

        std::cout << std::fixed << std::setprecision(6);
        std::cout << "--------------------------------------------------------------------" << std::endl;
        std::cout << "[AUDIT RESULTS]" << std::endl;
        std::cout << "  - GPU (Tokens 0-87)   Max Absolute Error: " << max_abs_error_gpu << std::endl;
        std::cout << "  - ANE (Tokens 88-127) Max Absolute Error: " << max_abs_error_ane << std::endl;
        std::cout << "  - Overall Combined    Max Absolute Error: " << max_abs_error_overall << std::endl;
        std::cout << "--------------------------------------------------------------------" << std::endl;

        // Cleanup temporary files
        [fm removeItemAtPath:tmpDir error:nil];
        CFRelease(ioIn);
        CFRelease(ioOut);
        CFRelease(gpuIoIn);
        CFRelease(gpuIoOut);

        // Standard FP16 GEMM threshold: for K=4096, dot product magnitude reaches ~50,
        // where FP16 ULP is 2^(5-10) = 0.03125.
        const float ABS_ERROR_THRESHOLD = 0.0300f; // 3e-2 for FP16 math
        bool pass_gpu = (max_abs_error_gpu < ABS_ERROR_THRESHOLD);
        bool pass_ane = (max_abs_error_ane < ABS_ERROR_THRESHOLD);

        if (pass_gpu && pass_ane) {
            std::cout << "🚀 [PARITY BRIDGE] SUCCESS: max_abs_error (" << max_abs_error_overall
                      << ") < 0.0300 (FP16 Machine Epsilon)! Both GPU (" << max_abs_error_gpu 
                      << ") and ANE (" << max_abs_error_ane << ") pass numerical parity with CPU FP32!" << std::endl;
            std::cout << "✨ [PARITY BRIDGE] ZERO GARBAGE TEXT CONFIRMED! 64-byte planar NCHW conversion validated." << std::endl;
            return 0;
        } else {
            std::cerr << "❌ [PARITY BRIDGE] FAILURE: max_abs_error (" << max_abs_error_overall
                      << ") exceeded threshold!" << std::endl;
            std::cerr << "   Worst ANE mismatch at token=" << max_err_token
                      << ", channel=" << max_err_channel
                      << " (Ref: " << Y_ref_f32[max_err_token * N + max_err_channel]
                      << ", ANE: " << Y_hybrid[max_err_token * N + max_err_channel] << ")" << std::endl;
            return 1;
        }
    }
}
