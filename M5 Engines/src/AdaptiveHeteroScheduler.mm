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

namespace m5 {

// Coordinator for dispatching and synchronizing GPU and ANE without burning CPU
class HeteroSyncCoordinator {
public:
    HeteroSyncCoordinator(id<MTLDevice> device) {
        m_sharedEvent = [device newSharedEvent];
        m_aneSemaphore = dispatch_semaphore_create(0);
        m_eventValue = 0;
    }

    ~HeteroSyncCoordinator() {
        m_sharedEvent = nil;
    }

    // Signals ANE completion to unblock waiting thread
    void signal_ane_complete() {
        dispatch_semaphore_signal(m_aneSemaphore);
    }

    // Waits for ANE in WFE (Wait-For-Event) sleep mode - ZERO CPU USAGE!
    void wait_ane_wfe() {
        dispatch_semaphore_wait(m_aneSemaphore, DISPATCH_TIME_FOREVER);
    }

    // Encode GPU signal
    void encode_gpu_signal(id<MTLCommandBuffer> cmdBuf) {
        m_eventValue++;
        [cmdBuf encodeSignalEvent:m_sharedEvent value:m_eventValue];
    }

    // Wait for GPU via MTLSharedEvent without CPU busy waiting
    void wait_gpu_wfe() {
        if (m_sharedEvent.signaledValue < m_eventValue) {
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            MTLSharedEventListener *listener = [[MTLSharedEventListener alloc] init];
            [m_sharedEvent notifyListener:listener atValue:m_eventValue block:^(id<MTLSharedEvent> event, uint64_t value) {
                dispatch_semaphore_signal(sem);
            }];
            dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
        }
    }

private:
    id<MTLSharedEvent> m_sharedEvent;
    dispatch_semaphore_t m_aneSemaphore;
    uint64_t m_eventValue;
};

} // namespace m5
