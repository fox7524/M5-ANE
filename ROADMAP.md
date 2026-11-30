# ⚡️ M5 HETERO-LLM ROADMAP (Apple Silicon ANE + GPU)

**Target Hardware:** Apple M5 Pro (18 CPU Cores, 20 GPU Cores, Neural Engine ANE, 150GB/s Unified Memory)  
**Goal:** Zero-Copy, Zero-Garbage-Text Heterogeneous Acceleration for Local Large Language Models.

---

## 📌 Architecture Philosophy (No Slop, True Hardware Reality)
1. **Garbage-Text Elimination:** Apple Neural Engine (`_ANEClient`) requires strict 64-byte row-stride aligned planar 4D NCHW (`[1, C, 1, S]`) FP16 tensors. Direct row-major mapping leads to DMA alignment faults. All bridges enforce 64-byte stride geometry and in-process `_ANEInMemoryModel`.
2. **Compute vs Bandwidth Specialization:**
   - **Prefill ($M \ge 32$ tokens):** Compute-bound $\implies$ Parallel Token-Splitting across GPU and ANE.
   - **Decode ($M = 1$ token):** Memory-bandwidth-bound $\implies$ Speculative Draft ANE execution or Layer Pipelining, avoiding microsecond barrier overheads.
3. **Native Backend over Interceptor Hacks:** Direct, clean C++ integration into inference runtimes rather than fragile runtime method swizzling.

---

## 🚀 Phase 1: GGUF / llama.cpp Native Integration (ACTIVE & CURRENT)

### [x] Milestone 1.1: Numerical Accuracy & Parity Bridge
- [x] Verified mathematical parity on $4096 \times 4096$ Linear Projection ($W$) with $M=128$ tokens ($X$).
- [x] GPU (88 tokens) + ANE (40 tokens) parallel execution.
- [x] Verified against CPU FP32 `cblas_sgemm` reference: `max_abs_error = 0.019157` (within FP16 epsilon).
- [x] Zero garbage text confirmed.

### [x] Milestone 1.2: ANE Hardware & Quantization Probing
- [x] ARM64 `cntvct_el0` 1000 MHz (1 ns resolution) timer telemetry.
- [x] Discovered ANE sustained throughput up to 64MB working sets.
- [x] Confirmed native INT8 `constexpr_affine_dequantize` (W8A16) execution on ANE: **1.43x speedup** over FP16 with 50% DRAM bandwidth savings.

### [x] Milestone 1.3: Adaptive Heterogeneous Scheduler
- [x] C++20 lock-free, zero-CPU-spin-lock `AdaptiveHeteroScheduler` with $\alpha = 0.25$ EMA closed-loop control.
- [x] Hardware WFE sleep synchronization via `MTLSharedEvent` and `dispatch_semaphore`.
- [x] SMC Power Observer with 10ms sampling: 135W burst detection triggers instant +15% feed-forward offload to 4W ANE before thermal throttling.

### [ ] Milestone 1.4: 4-Mode Selector in M5 MenuBar App
- [ ] **Mode 1: Direct Tensor Splitting (Brute-Force)** — Synchronous row/col division between GPU and ANE per layer.
- [ ] **Mode 2: Speculative Draft (High Throughput)** — ANE runs 0.5B-1B draft model at 4W; GPU verifies batch.
- [ ] **Mode 3: Layer Pipelining** — Attention on GPU while subsequent FFN executes concurrently on ANE.
- [ ] **Mode 4: Safe Hybrid** — Prefill token-split (ANE+GPU); Decode 100% GPU pass-through.

### [ ] Milestone 1.5: Native ggml-backend-ane
- [ ] Clean C++ backend plugin for `llama.cpp` (`ggml_backend_ane_init`).
- [ ] Zero IPC / Zero Unix Domain Socket overhead: in-process direct memory sharing.

---

## 🔮 Phase 2: Apple MLX Native Graph Bridge (UPCOMING)
- [ ] Remove Python socket daemon stub.
- [ ] C++ extension for MLX Core (`mlx.core.fast`) registering custom ANE operations.
- [ ] Planar NCHW conversion inside MLX Metal allocator stream.
- [ ] Evaluation with open-source MLX models (Qwen, Llama, Mistral).

---

## 📦 Directory Structure (Clean & Organized)
```text
M5/
├── M5 Engines/
│   ├── include/                # C++20 headers (Scheduler, Power Observer, ANE Bridge)
│   ├── src/                    # Implementations
│   ├── tests/                  # Standalone verification suites
│   ├── tools/                  # ANE SRAM & Quant Prober
│   └── release/                # Ready-to-deploy engine binaries
├── M5 Ultimate/
│   └── M5UltimateApp/          # Native macOS SwiftUI MenuBar App & Daemon
├── OLD/                        # Archived legacy prototypes & dumps (gitignored)
├── ROADMAP.md                  # Project master roadmap
└── README.md                   # High-level architecture summary
```
