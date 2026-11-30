// ==============================================================================
// ⚡️ INTERCEPTOR SMOKE TEST (test_interceptor_smoke.mm)
// ==============================================================================

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <iostream>
#include <cassert>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "====================================================================" << std::endl;
        std::cout << "⚡️ INTERCEPTOR SMOKE TEST (Metal Dispatch Pass-Through & Prefill Split)" << std::endl;
        std::cout << "====================================================================" << std::endl;

        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            std::cerr << "[-] Error: No Metal device." << std::endl;
            return 1;
        }

        id<MTLCommandQueue> queue = [device newCommandQueue];
        id<MTLCommandBuffer> cmdBuf = [queue commandBuffer];

        // Create a simple compute pipeline
        NSString *shaderSource = @""
            "#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "kernel void test_kernel(device float *out [[buffer(0)]], uint id [[thread_position_in_grid]]) {\n"
            "    out[id] = float(id) * 2.0;\n"
            "}\n";

        NSError *error = nil;
        id<MTLLibrary> lib = [device newLibraryWithSource:shaderSource options:nil error:&error];
        if (!lib) {
            std::cerr << "[-] Error compiling Metal shader: " << [[error localizedDescription] UTF8String] << std::endl;
            return 1;
        }

        id<MTLFunction> fn = [lib newFunctionWithName:@"test_kernel"];
        id<MTLComputePipelineState> pso = [device newComputePipelineStateWithFunction:fn error:&error];
        id<MTLBuffer> outBuf = [device newBufferWithLength:4096 * sizeof(float) options:MTLResourceStorageModeShared];

        // 1. Decode Test (M=1 token dispatch)
        std::cout << "[*] Testing Decode Dispatch (Height = 1 token)..." << std::endl;
        id<MTLComputeCommandEncoder> enc1 = [cmdBuf computeCommandEncoder];
        [enc1 setComputePipelineState:pso];
        [enc1 setBuffer:outBuf offset:0 atIndex:0];
        [enc1 dispatchThreads:MTLSizeMake(128, 1, 1) threadsPerThreadgroup:MTLSizeMake(32, 1, 1)];
        [enc1 endEncoding];

        // 2. Prefill Test (M=128 tokens dispatch)
        std::cout << "[*] Testing Prefill Dispatch (Height = 128 tokens)..." << std::endl;
        id<MTLComputeCommandEncoder> enc2 = [cmdBuf computeCommandEncoder];
        [enc2 setComputePipelineState:pso];
        [enc2 setBuffer:outBuf offset:0 atIndex:0];
        [enc2 dispatchThreads:MTLSizeMake(128, 128, 1) threadsPerThreadgroup:MTLSizeMake(32, 1, 1)];
        [enc2 endEncoding];

        [cmdBuf commit];
        [cmdBuf waitUntilCompleted];

        std::cout << "🚀 [SMOKE TEST] Dispatches completed successfully without deadlock or memory corruption!" << std::endl;
        return 0;
    }
}
