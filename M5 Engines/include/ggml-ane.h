// ==============================================================================
// ⚡️ GGML ANE BACKEND HEADER (ggml-ane.h)
// ==============================================================================
// Native Apple Neural Engine (ANE) hardware backend for llama.cpp / GGUF.
// Provides zero-copy IOSurface planar 4D NCHW execution for heavy linear projections.
// ==============================================================================

#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef uint8_t ggml_guid_t[16];

struct ggml_backend_device {
    const char * name;
    const char * description;
    size_t memory_free;
    size_t memory_total;
};

struct ggml_backend {
    ggml_guid_t guid;
    const char * name;
    void * context;
};

typedef struct ggml_backend_device * ggml_backend_dev_t;
typedef struct ggml_backend * ggml_backend_t;

// Checks whether Apple Neural Engine hardware is reachable on this Mac
bool ggml_backend_is_ane_available(void);

// Initializes and returns the native ANE backend instance
ggml_backend_t ggml_backend_ane_init(void);

// Returns ANE backend device descriptor
ggml_backend_dev_t ggml_backend_ane_get_device(void);

// ANE Backend configuration
void ggml_backend_ane_set_token_threshold(size_t min_tokens);
size_t ggml_backend_ane_get_token_threshold(void);

#ifdef __cplusplus
}
#endif
