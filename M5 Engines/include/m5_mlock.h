// ==============================================================================
// ⚡️ M5 MEMORY LOCKING & ZERO-SWAP ENGINE (m5_mlock.h)
// ==============================================================================
// Prevents macOS dynamic_pager memory compression and swap eviction for 27B/32B
// LLM models on Apple Silicon Unified Memory.
// ==============================================================================

#ifndef M5_MLOCK_H
#define M5_MLOCK_H

#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Locks entire address space of current process into physical RAM
int m5_lock_process_memory(void);

// Unlocks process memory
int m5_unlock_process_memory(void);

// Advises kernel to prefetch and keep specific tensor buffer in physical RAM
int m5_advise_tensor_memory(void* ptr, size_t size);

#ifdef __cplusplus
}
#endif

#endif // M5_MLOCK_H
