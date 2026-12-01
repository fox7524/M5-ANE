// ==============================================================================
// ⚡️ ADAPTIVE HETERO SCHEDULER IMPLEMENTATION (AdaptiveHeteroScheduler.mm)
// ==============================================================================
// Implements zero-CPU-spin-lock coordination between Metal GPU and ANE.
// Uses Apple Silicon MTLSharedEvent / dispatch_semaphore for WFE sleep.
// ==============================================================================

#import "AdaptiveHeteroScheduler.hpp"
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <dispatch/dispatch.h>
#include <iostream>
#include <atomic>

namespace m5 {

// Coordinator for dispatching and synchronizing GPU and ANE without burning CPU or deadlocking
class HeteroSyncCoordinator {
public:
    HeteroSyncCoordinator(id<MTLDevice> device) {
        if (device) {
            m_sharedEvent = [device newSharedEvent];
        }
        m_listener = [[MTLSharedEventListener alloc] init];
        m_aneSemaphore = dispatch_semaphore_create(0);
        m_eventValue.store(0, std::memory_order_relaxed);
    }

    ~HeteroSyncCoordinator() {
        m_sharedEvent = nil;
        m_listener = nil;
    }

    // Signals ANE completion to unblock waiting thread
    void signal_ane_complete() {
        dispatch_semaphore_signal(m_aneSemaphore);
    }

    // Waits for ANE in WFE (Wait-For-Event) sleep mode with 500ms timeout protection
    bool wait_ane_wfe(uint64_t timeout_ms = 500) {
        dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout_ms * NSEC_PER_MSEC));
        long result = dispatch_semaphore_wait(m_aneSemaphore, timeout);
        return (result == 0);
    }

    // Encode GPU signal
    void encode_gpu_signal(id<MTLCommandBuffer> cmdBuf) {
        if (!cmdBuf || !m_sharedEvent) return;
        uint64_t nextVal = m_eventValue.fetch_add(1, std::memory_order_acq_rel) + 1;
        [cmdBuf encodeSignalEvent:m_sharedEvent value:nextVal];
    }

    // Wait for GPU via MTLSharedEvent with timeout protection against deadlocks
    bool wait_gpu_wfe(uint64_t timeout_ms = 500) {
        if (!m_sharedEvent) return true;
        uint64_t targetVal = m_eventValue.load(std::memory_order_acquire);
        if (m_sharedEvent.signaledValue >= targetVal) {
            return true;
        }

        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [m_sharedEvent notifyListener:m_listener atValue:targetVal block:^(id<MTLSharedEvent> event, uint64_t value) {
            dispatch_semaphore_signal(sem);
        }];

        dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout_ms * NSEC_PER_MSEC));
        long result = dispatch_semaphore_wait(sem, timeout);
        return (result == 0);
    }

private:
    id<MTLSharedEvent> m_sharedEvent;
    MTLSharedEventListener *m_listener;
    dispatch_semaphore_t m_aneSemaphore;
    std::atomic<uint64_t> m_eventValue;
};

} // namespace m5
