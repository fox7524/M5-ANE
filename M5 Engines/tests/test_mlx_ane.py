#!/usr/bin/env python3
# ==============================================================================
# 🧪 M5 MLX ANE BRIDGE VERIFICATION TEST
# ==============================================================================

import sys
import os
import mlx.core as mx
import numpy as np

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "mlx_bridge")))
from m5_mlx_ane import ANELinear, get_telemetry

def main():
    print("=" * 60)
    print("⚡️ [M5 TEST] Testing Apple MLX Core with Native ANE Bridge")
    print("=" * 60)

    # Layer dimensions: 128 tokens x 4096 hidden -> 11008 FFN intermediate
    M = 128
    K = 4096
    N = 11008

    print(f"Creating MLX input tensor: [{M}, {K}] (FP16)")
    x = mx.random.normal(shape=(M, K)).astype(mx.float16)

    print(f"Instantiating ANE Linear Layer: [{K} -> {N}]")
    ane_layer = ANELinear(in_features=K, out_features=N)

    # 1. Evaluate with ANE
    print("Executing on M5 Pro ANE...")
    y_ane = ane_layer(x)
    mx.eval(y_ane)
    print(f"ANE Output Shape: {y_ane.shape}, Dtype: {y_ane.dtype}")

    # 2. Evaluate with MLX GPU baseline for ground truth
    print("Executing GPU Reference Baseline (mx.matmul)...")
    y_ref = mx.matmul(x, ane_layer.weight.T)
    mx.eval(y_ref)

    # 3. Calculate absolute difference
    diff = np.abs(np.array(y_ane) - np.array(y_ref))
    max_err = float(np.max(diff))
    mean_err = float(np.mean(diff))

    print("-" * 60)
    print(f"Max Absolute Error:  {max_err:.6f}")
    print(f"Mean Absolute Error: {mean_err:.6f}")

    telemetry = get_telemetry()
    print(f"ANE Invocations:     {telemetry['ane_eval_count']}")
    print(f"Avg ANE Latency:     {telemetry['ane_avg_us']:.2f} µs")

    if max_err < 0.05:
        print("✅ [VERIFICATION PASSED] MLX ANE Bridge is numerically identical to GPU!")
        return 0
    else:
        print("❌ [VERIFICATION FAILED] Error too high!")
        return 1

if __name__ == "__main__":
    sys.exit(main())
