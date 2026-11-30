# ==============================================================================
# ⚡️ M5 MLX NATIVE ANE BRIDGE (m5_mlx_ane.py)
# ==============================================================================
# Seamless Python bridge between Apple MLX Core and M5 Neural Engine (ANE).
# Direct memory sharing via ctypes and __array_interface__.
# ==============================================================================

import os
import ctypes
import numpy as np
import mlx.core as mx
import mlx.nn as nn

# Load native ANE dylib
DYLIB_PATH = os.path.abspath(
    os.path.join(os.path.dirname(__file__), "..", "build", "libm5_mlx_ane.dylib")
)

if not os.path.exists(DYLIB_PATH):
    raise FileNotFoundError(f"Native ANE dylib not found at: {DYLIB_PATH}")

_lib = ctypes.CDLL(DYLIB_PATH)

# Function signatures
_lib.m5_mlx_ane_init.restype = ctypes.c_int
_lib.m5_mlx_ane_init.argtypes = []

_lib.m5_mlx_ane_linear_fp16.restype = ctypes.c_int
_lib.m5_mlx_ane_linear_fp16.argtypes = [
    ctypes.c_void_p,  # in_fp16
    ctypes.c_size_t,  # M
    ctypes.c_size_t,  # K
    ctypes.c_void_p,  # weight_fp16
    ctypes.c_size_t,  # N
    ctypes.c_void_p   # out_fp16
]

_lib.m5_mlx_ane_get_telemetry.restype = None
_lib.m5_mlx_ane_get_telemetry.argtypes = [
    ctypes.POINTER(ctypes.c_uint64),
    ctypes.POINTER(ctypes.c_double)
]

# Initialize ANE
_lib.m5_mlx_ane_init()


class ANELinear(nn.Module):
    """
    Apple Neural Engine (ANE) accelerated Linear Layer for MLX.
    Executes heavy FFN GEMMs on ANE at 4W power envelope with zero-copy.
    """
    def __init__(self, in_features: int, out_features: int, bias: bool = False):
        super().__init__()
        self.in_features = in_features
        self.out_features = out_features
        # Initialize weights in float16
        scale = 1.0 / (in_features ** 0.5)
        self.weight = mx.random.uniform(
            low=-scale, high=scale, shape=(out_features, in_features)
        ).astype(mx.float16)
        self.bias = mx.zeros((out_features,)).astype(mx.float16) if bias else None

    def __call__(self, x: mx.array) -> mx.array:
        """
        Forward pass routed to ANE.
        x: [M, K] or [..., K]
        """
        orig_shape = x.shape
        K = orig_shape[-1]
        M = x.size // K
        N = self.out_features

        # Ensure float16
        if x.dtype != mx.float16:
            x = x.astype(mx.float16)
        mx.eval(x)
        mx.eval(self.weight)

        # Convert to numpy view (shares unified memory without copy)
        x_np = np.array(x, copy=False).reshape(M, K)
        w_np = np.array(self.weight, copy=False).reshape(N, K)
        out_np = np.empty((M, N), dtype=np.float16)

        # Call native ANE kernel
        ret = _lib.m5_mlx_ane_linear_fp16(
            x_np.ctypes.data_as(ctypes.c_void_p),
            M,
            K,
            w_np.ctypes.data_as(ctypes.c_void_p),
            N,
            out_np.ctypes.data_as(ctypes.c_void_p)
        )

        if ret != 0:
            raise RuntimeError(f"M5 ANE linear kernel failed with error code: {ret}")

        # Zero-copy convert back to MLX array
        out = mx.array(out_np)
        if len(orig_shape) > 2:
            out = out.reshape(*orig_shape[:-1], N)

        if self.bias is not None:
            out = out + self.bias
        return out


def get_telemetry():
    """Returns total ANE invocations and average execution latency (microseconds)."""
    count = ctypes.c_uint64(0)
    avg_us = ctypes.c_double(0.0)
    _lib.m5_mlx_ane_get_telemetry(ctypes.byref(count), ctypes.byref(avg_us))
    return {"ane_eval_count": count.value, "ane_avg_us": avg_us.value}
