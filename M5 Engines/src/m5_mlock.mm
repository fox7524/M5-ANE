// ==============================================================================
// ⚡️ M5 MEMORY LOCKING & ZERO-SWAP ENGINE (m5_mlock.mm)
// ==============================================================================

#import <Foundation/Foundation.h>
#include "m5_mlock.h"
#include <sys/mman.h>
#include <sys/resource.h>
#include <unistd.h>
#include <iostream>

int m5_lock_process_memory(void) {
    // Elevate RLIMIT_MEMLOCK to infinity / maximum possible
    struct rlimit rl;
    if (getrlimit(RLIMIT_MEMLOCK, &rl) == 0) {
        rl.rlim_cur = rl.rlim_max;
        setrlimit(RLIMIT_MEMLOCK, &rl);
    }

    // Lock all current and future mapped pages into physical RAM
    int rc = mlockall(MCL_CURRENT | MCL_FUTURE);
    if (rc == 0) {
        NSLog(@"[M5 MLOCK] Successfully locked process memory into physical RAM (Zero-Swap active).");
        return 0;
    } else {
        NSLog(@"[M5 MLOCK] mlockall notice (errno: %d, %s) - continuing with opportunistic madvise.", errno, strerror(errno));
        return rc;
    }
}

int m5_unlock_process_memory(void) {
    return munlockall();
}

int m5_advise_tensor_memory(void* ptr, size_t size) {
    if (!ptr || size == 0) return -1;
    
    // Page-align address and length for madvise
    uintptr_t addr = (uintptr_t)ptr;
    long page_size = sysconf(_SC_PAGESIZE);
    uintptr_t aligned_addr = addr & ~(page_size - 1);
    size_t aligned_len = (size + (addr - aligned_addr) + page_size - 1) & ~(page_size - 1);

    // MADV_WILLNEED tells XNU kernel to page-in immediately
    int rc1 = madvise((void*)aligned_addr, aligned_len, MADV_WILLNEED);
    
    // Opportunistic mlock on this tensor buffer
    int rc2 = mlock((void*)aligned_addr, aligned_len);
    
    return (rc1 == 0 || rc2 == 0) ? 0 : -1;
}
