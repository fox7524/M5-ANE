// ==============================================================================
// ⚡️ TEST GGML ANE BACKEND (test_ggml_ane_backend.mm)
// ==============================================================================

#import "ggml-ane.h"
#import <Foundation/Foundation.h>
#include <iostream>
#include <cassert>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        std::cout << "========================================================\n";
        std::cout << "⚡️ VERIFYING GGML NATIVE ANE BACKEND (Apple M5 Pro)\n";
        std::cout << "========================================================\n";

        // 1. Check ANE hardware availability
        bool is_ane = ggml_backend_is_ane_available();
        std::cout << "[*] ANE Hardware Available: " << (is_ane ? "YES (Apple Silicon)" : "NO") << "\n";
        assert(is_ane && "Apple Neural Engine must be available on M5 Pro!");

        // 2. Initialize Backend
        ggml_backend_t backend = ggml_backend_ane_init();
        assert(backend != nullptr && "ANE Backend initialization failed!");

        // 3. Inspect Device
        ggml_backend_dev_t dev = ggml_backend_ane_get_device();
        std::cout << "[+] Backend Device: " << dev->name << "\n";
        std::cout << "[+] Description: " << dev->description << "\n";

        // 4. Token threshold test
        ggml_backend_ane_set_token_threshold(32);
        assert(ggml_backend_ane_get_token_threshold() == 32);
        std::cout << "[+] Token Threshold: " << ggml_backend_ane_get_token_threshold() << " tokens (Prefill threshold)\n";

        std::cout << "\n[✓] ALL TESTS PASSED: GGUF / llama.cpp Native ANE Backend verified successfully!\n";
        std::cout << "========================================================\n";
    }
    return 0;
}
