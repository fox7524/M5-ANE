# LM Studio Emergency Recovery, Reversible M5 App Switch & Phase 3.1 ANE Dispatch Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Restore all broken LM Studio runtimes (`llama.cpp` and `mlx-llm`) and poisoned internal caches to 100% working order, fix `crack_lmstudio.js` + `M5 Ultimate.app` so it acts as a non-destructive 1-click ON/OFF switch, and complete Phase 3.1 real ANE compute graph execution (`libggml-ane.dylib`) in `llama.cpp`.

**Architecture:**

1. **Incident Recovery (`~/.lmstudio/`):** Repair the 11 `venvstacks` environments under `extensions/backends/vendor/_amphibian/` by restoring `python3.11.orig` in the two base CPython layers (`@10`, `@11`), recreating the deleted `python3.11`, `python3`, and `python_` symlinks in all 9 app/framework layers according to each layer's `pyvenv.cfg`, restoring `llama-server.orig` in `llama.cpp` `2.83.0` and `2.84.0`, removing fake `9.9.9-M5` directories, and scrubbing `9.9.9` poison entries from `~/.lmstudio/.internal/*.json`.
2. **Phase 3.1 ANE Backend (`ggml-ane.mm` & `llama.cpp`):** Diagnose and fix the `ggml_backend_sched` op-claiming and buffer-ownership gate in `M5 Engines/src/ggml-ane.mm` so `ANE-M5Pro` claims eligible Q4\_K / Q8\_0 / F16 / F32 `MUL_MAT` nodes during `llama-server` inference while keeping `M5_ANE_SELFCHECK=1` numerical parity (`max_rel_err < 0.03`).
3. **Reversible M5 Switch (`M5 Engines/crack_lmstudio.js` & `BackendManager.swift`):** Replace destructive symlink-following and invalid `--tensor-split 18,20` wrappers with an atomic, idempotent `llama-server` toggle that sets `GGML_BACKEND_PATH` to load `libggml-ane.dylib` when ON and restores stock `llama-server.orig` when OFF (`--revert`), without touching `vendor/_amphibian` or `.internal/*.json`.

**Tech Stack:** C++17 / Objective-C++ (`ggml-ane.mm`, `llama.cpp`), Node.js (`crack_lmstudio.js`), Swift (`BackendManager.swift`), zsh/python3 recovery tooling.

***

## 1. Current State Analysis (Root Cause of LM Studio Outage)

1. **Corrupted Amphibian Python Environments (`~/.lmstudio/extensions/backends/vendor/_amphibian/`):**
   * `crack_lmstudio.js` used `fs.statSync` (follows symlinks) instead of `fs.lstatSync` when scanning `_amphibian`.
   * In base layers `cpython3.11-mac-arm64@10/bin` and `cpython3.11-mac-arm64@11/bin`, `python3.11` was overwritten with a bash wrapper (`python3.11.orig` holds the intact Mach-O binary), and `python` / `python3` symlinks were removed.
   * In 9 derived layers (`app-mlx-generate-mac26-arm64@44`, `@41`, `@38`, `@33`, `app-mlx-generate-mac14-arm64@39`, `@34`, `@33`, `app-harmony-mac-arm64@6`, `framework-torch-mac-arm64@0`), `bin/python` is an LM Studio zsh wrapper that checks `test -L "$script_dir/python_"` and execs `python_`. `crack_lmstudio.js` deleted the `python_`, `python3`, and `python3.11` symlinks, causing every MLX runtime to fail immediately with `Broken virtual environment: python_ symlink is missing`.
2. **Broken `llama-server` Wrapper (`~/.lmstudio/extensions/backends/llama.cpp-mac-arm64-apple-metal-advsimd-2.83.0` & `2.84.0`):**
   * `crack_lmstudio.js` replaced `llama-server` with a bash wrapper passing `--tensor-split 18,20`. Passing two split values on a single Metal GPU or during capability probes causes `llama-server` to exit with an error. `llama-server.orig` is intact in both directories.
3. **Poisoned LM Studio Internal State (`~/.lmstudio/.internal/`):**
   * Fake extension packs `llama.cpp-mac-arm64-apple-metal-advsimd-9.9.9-M5` and `mlx-llm-mac-arm64-apple-metal-nax-advsimd-9.9.9-M5` polluted `internal-engine-index.json` (and `.bak.1`, `.bak.2`) and `persistent-extension-pack-state.json`.
   * `draft-model-compatibility-cache.json` recorded `"oldestEngineVersion": "9.9.9"` for 5 models (`Qwythos-9B`, `Qwen3.6-27B`, `MLX-Qwen3.5-27B`, `supergemma4-26b`, `Qwen2.5-14B`), making LM Studio reject real MLX runtimes (`1.15.2 < 9.9.9`).
4. **Phase 3.1 `ggml-ane.mm` `MUL_MAT` Dispatch Gap:**
   * `dev_get_type` returns `GGML_BACKEND_DEVICE_TYPE_ACCEL`. In `llama.cpp:229-232`, `ACCEL` devices are excluded from `model.devices`, so weights are allocated in Metal (`GPU`) or CPU buffers.
   * `ggml_backend_sched` only offloads an op to an `ACCEL` backend when `dev_supports_op`, `dev_supports_buft` (for the weight/input buffer types, or host-accessible unified memory buffers), and `dev_offload_op` all return `true`. Currently `dev_supports_buft` in `ggml-ane.mm` only accepts its own buffer type (`buft->iface.get_name == ane_buft_get_name`) or CPU host buffers, rejecting unified-memory Metal weight buffers (`MTL0`).

***

## 2. Proposed Changes

### Task 1: Emergency Restoration of LM Studio Runtimes & Internal State

**Files Modified / Cleaned:**

* `/Users/fox/.lmstudio/extensions/backends/vendor/_amphibian/cpython3.11-mac-arm64@10/bin/*`
* `/Users/fox/.lmstudio/extensions/backends/vendor/_amphibian/cpython3.11-mac-arm64@11/bin/*`
* `/Users/fox/.lmstudio/extensions/backends/vendor/_amphibian/app-mlx-generate-mac26-arm64@44/bin/*` (and `@41`, `@38`, `@33`)
* `/Users/fox/.lmstudio/extensions/backends/vendor/_amphibian/app-mlx-generate-mac14-arm64@39/bin/*` (and `@34`, `@33`)
* `/Users/fox/.lmstudio/extensions/backends/vendor/_amphibian/app-harmony-mac-arm64@6/bin/*`
* `/Users/fox/.lmstudio/extensions/backends/vendor/_amphibian/framework-torch-mac-arm64@0/bin/*`
* `/Users/fox/.lmstudio/extensions/backends/llama.cpp-mac-arm64-apple-metal-advsimd-2.83.0/*`
* `/Users/fox/.lmstudio/extensions/backends/llama.cpp-mac-arm64-apple-metal-advsimd-2.84.0/*`
* `/Users/fox/.lmstudio/.internal/internal-engine-index.json` (plus `.bak.1`, `.bak.2`)
* `/Users/fox/.lmstudio/.internal/persistent-extension-pack-state.json`
* `/Users/fox/.lmstudio/.internal/draft-model-compatibility-cache.json`

**Step 1: Restore base CPython `@10` and `@11` binaries and symlinks**
In both `cpython3.11-mac-arm64@10/bin` and `cpython3.11-mac-arm64@11/bin`:

* Move `python3.11.orig` back to `python3.11` (`chmod 755`).
* Create relative symlinks `python -> python3.11` and `python3 -> python3.11`.
* Delete `python3.11.patched`, `python3.11_ents.xml`, and `libmetal_interceptor.dylib`.

**Step 2: Restore all 9 derived Amphibian virtual environments**
For each derived environment in `_amphibian`:

* Read `pyvenv.cfg` to determine the exact base CPython directory (`cpython3.11-mac-arm64@10` or `cpython3.11-mac-arm64@11`).
* Remove leftover `.patched`, `.orig`, `_ents.xml`, and `libmetal_interceptor.dylib` from `bin/`.
* Ensure `bin/python` is the intact LM Studio zsh launcher script.
* Recreate relative symlinks in `bin/`:
  * `python3.11 -> ../../cpython3.11-mac-arm64@<10|11>/bin/python3.11`
  * `python3 -> python3.11`
  * `python_ -> python3.11`

**Step 3: Restore `llama.cpp` `2.83.0` and `2.84.0` to 100% stock**
In both `llama.cpp-mac-arm64-apple-metal-advsimd-2.83.0` and `2.84.0`:

* Move `llama-server.orig` back to `llama-server` (`chmod 755`).
* Delete `llama-server.patched`, `llama-server_ents.xml`, and `libmetal_interceptor.dylib`.

**Step 4: Remove fake `9.9.9-M5` directories and scrub `.internal/*.json`**

* Remove `/Users/fox/.lmstudio/extensions/backends/llama.cpp-mac-arm64-apple-metal-advsimd-9.9.9-M5`, `/Users/fox/.lmstudio/extensions/backends/mlx-llm-mac-arm64-apple-metal-nax-advsimd-9.9.9-M5`, and `/Users/fox/.lmstudio/extensions/backends/m5_godmode_interceptor.dylib`.
* Clean `internal-engine-index.json` (and `.bak.1`, `.bak.2`) to remove any `9.9.9` or `-M5` entries.
* Clean `persistent-extension-pack-state.json` to remove `*-M5` keys.
* Clean `draft-model-compatibility-cache.json` by replacing `"oldestEngineVersion": "9.9.9"` with `"1.11.0"`.

**Step 5: Verify stock LM Studio runtimes**

* Run `/Users/fox/.lmstudio/extensions/backends/llama.cpp-mac-arm64-apple-metal-advsimd-2.84.0/llama-server --version`.
* Run `/Users/fox/.lmstudio/extensions/backends/vendor/_amphibian/app-mlx-generate-mac26-arm64@44/bin/python -c "import mlx.core as mx; print(mx.__version__)"`.
* Confirm both succeed with exit code `0`.

***

### Task 2: Complete Phase 3.1 Real ANE Compute Graph Execution (`prove_dispatch`)

**Files:**

* Modify: `/Users/fox/Documents/PROJECTS/M5/M5 Engines/src/ggml-ane.mm`
* Verify against: `/Users/fox/Documents/PROJECTS/M5/third_party/llama.cpp/src/llama.cpp`

**Step 1: Run diagnostic probe with `M5_ANE_DIAG=1`**

* Launch `/Users/fox/Documents/PROJECTS/M5/third_party/llama.cpp/build/bin/llama-server` with `GGML_BACKEND_PATH=/Users/fox/Documents/PROJECTS/M5/M5\ Engines/build/libggml-ane.dylib`, `M5_ANE_DIAG=1`, and model `/Users/fox/.llm/LLModels/lmstudio-community/Nemotron-3.5-Bolt-E4B-GGUF/Nemotron-3.5-Bolt-E4B-Q4_K_M.gguf`.
* Observe `[M5 ANE][diag]` output and `ggml_backend_sched` behavior during a 16-token `/v1/completions` request.

**Step 2: Fix `dev_supports_buft` & scheduler offload in `M5 Engines/src/ggml-ane.mm`**

* On Apple Silicon M5 Pro unified memory, `MTL0` (Metal shared buffers) and `CPU` host buffers both return a valid CPU-readable host pointer via `tensor->data` (`ggml_backend_buft_is_host` or unified-memory Metal buffer).
* Update `dev_supports_buft` in `/Users/fox/Documents/PROJECTS/M5/M5 Engines/src/ggml-ane.mm` to accept host-accessible unified memory buffers (`ggml_backend_buft_is_host(buft)` or Metal shared unified memory buffers `strncmp(ggml_backend_buft_name(buft), "Metal", 5) == 0` / `"MTL"`) so `ggml_backend_sched` allows `ANE-M5Pro` to evaluate `MUL_MAT` ops whose weights were loaded into Metal/CPU unified memory without duplicating weight memory.
* Ensure `ane_mul_mat_eval` reads weight data directly from `w->data` (which is unified memory on Apple Silicon) when building the cached FP16 weight blob (`get_or_create_weight_entry`), and uses `ggml_backend_tensor_get` as a safe fallback if `w->data` is not directly mapped.

**Step 3: Rebuild `libggml-ane.dylib` and verify real ANE dispatch + parity**

* Run `cmake --build "/Users/fox/Documents/PROJECTS/M5/M5 Engines/build" --target ggml-ane -j 8`.
* Run `llama-server` with `M5_ANE_VERBOSE=1 M5_ANE_SELFCHECK=1` and execute a completion request.
* Confirm stderr contains:
  * `[M5 ANE] evaluated mul_mat: tokens=... K=... N=... in ... us`
  * `[M5 ANE] selfcheck parity: ... max_rel_err < 0.03`
  * Non-zero `ane_eval_count` at shutdown.

***

### Task 3: Fix `crack_lmstudio.js` & `M5 Ultimate.app` to Be a Clean Reversible Switch

**Files:**

* Modify: `/Users/fox/Documents/PROJECTS/M5/M5 Engines/crack_lmstudio.js`
* Modify: `/Users/fox/Documents/PROJECTS/M5/M5 Ultimate/M5UltimateApp/BackendManager.swift`

**Step 1: Rewrite `M5 Engines/crack_lmstudio.js` as a strict, non-destructive toggle**

* **Remove all `_amphibian` Python patching:** Never touch `vendor/_amphibian` symlinks or Python binaries.
* **Remove `--tensor-split 18,20`:** Never inject invalid multi-GPU flags into `llama-server`.
* **Clean Inject Mode (`node crack_lmstudio.js`):**
  * Target only real `llama.cpp-mac-arm64-apple-metal-advsimd-*` backend folders.
  * Back up the real Mach-O binary to `llama-server.orig` (verifying first that `llama-server` is a Mach-O binary and not already a wrapper script).
  * Copy the built `libggml-ane.dylib` (and `libmetal_interceptor.dylib` if present) alongside or reference `/Users/fox/Documents/PROJECTS/M5/M5 Engines/build/libggml-ane.dylib`.
  * Write a clean `#!/bin/zsh` wrapper at `llama-server` that exports `GGML_BACKEND_PATH="/Users/fox/Documents/PROJECTS/M5/M5 Engines/build/libggml-ane.dylib"` (plus M5 tuning env vars) and `exec`s `"$DIR/llama-server.orig" "$@"` directly without altering CLI arguments.
* **Clean Revert Mode (`node crack_lmstudio.js --revert`):**
  * For every `llama.cpp-*` backend directory, if `llama-server.orig` exists, atomically move `llama-server.orig` back to `llama-server`, remove any `.patched` / `.dylib` / `_ents.xml` artifacts, and leave the directory 100% identical to stock LM Studio.

**Step 2: Update `BackendManager.swift` in `M5 Ultimate.app`**

* Ensure `checkLMStudioInjectionStatus()` checks for the presence of the clean M5 wrapper marker (`GGML_BACKEND_PATH` / `M5_ULTIMATE_ACTIVE`) in the active `llama.cpp` runtime's `llama-server`.
* Rebuild `M5 Ultimate.app` via `build_app.sh` so the menu bar / window switch ("Enjekte Et" / "Kaldır") cleanly toggles between M5 ANE+GPU mode and 100% stock LM Studio.

***

## 3. Verification Steps

1. **Stock Restoration Check (Switch OFF):**
   * Run `node "/Users/fox/Documents/PROJECTS/M5/M5 Engines/crack_lmstudio.js" --revert`.
   * Verify `file ~/.lmstudio/extensions/backends/llama.cpp-mac-arm64-apple-metal-advsimd-2.84.0/llama-server` reports `Mach-O 64-bit executable arm64`.
   * Verify all 11 `_amphibian` environments execute `bin/python -V` -> `Python 3.11.x` with zero symlink errors.
   * Verify `grep -rn "9.9.9" ~/.lmstudio/.internal/` returns 0 matches.
2. **Phase 3.1 ANE Dispatch Check:**
   * Run `third_party/llama.cpp/build/bin/llama-server` with `GGML_BACKEND_PATH` pointing to `M5 Engines/build/libggml-ane.dylib` on `Nemotron-3.5-Bolt-E4B-Q4_K_M.gguf`, send a prompt, and verify `[M5 ANE] evaluated mul_mat` logs and `max_rel_err < 0.03`.
3. **M5 Switch Round-Trip Check (ON -> OFF):**
   * Run `node "/Users/fox/Documents/PROJECTS/M5/M5 Engines/crack_lmstudio.js"` (ON) -> verify `BackendManager` detects injected state and `llama-server --version` runs cleanly.
   * Run `node "/Users/fox/Documents/PROJECTS/M5/M5 Engines/crack_lmstudio.js" --revert` (OFF) -> verify `llama-server` returns to stock Mach-O executable with zero leftover files.
