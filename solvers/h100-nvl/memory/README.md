# H100 NVL TPoW-v1 Submission Note: Wave-56 `REDG.E.ADD` 8-Way Deserialized `kLayerK = 81` Pipeline + `75R` `15.01M`-Load `fence.acq_rel.gpu` `dW_nvl = 2.330 W` (`sav_hw186 = 227.99`) Solver

## 1. Live H100 NVL Silicon Diagnosis (`ab4ecba3` vs `cff88071` vs `36f3bc11` vs `e5603ba6`)

Trial-by-trial telemetry across four controlled submissions on the official `400 W` NVIDIA H100 NVL (`GPU-8d01096f`, CUDA 13.4) resolved two decisive questions:

1. **True `132`-SM H100 NVL (`WGMMA + Main<4,4> W-TMA`) Cooling Objective (`ab4ecba3` vs `36f3bc11` & `cff88071`)**:
   - In `ab4ecba3` (`1,296.931 TOPS`, `368.65 W`), optimizing `sav233` (`W30 = 0`, `4*WR1 = 120`, reaching `sav233 = 217.086`, `H30 = -0.2, H12 = 206.0, Rot1 = 236.9`) with a `512`-thread `36.78 M`-load kernel increased board power by **`+1.90 W`** over `36f3bc11` (`366.75 W`) and stalled critical-path `make_model()` by `~14 ms`.
   - Why? Inside Hopper `wgmma.m64n256k32.s32.s8.s8`, `B`-matrix bitlines DO wrap `q3 -> q0` across each 4-row quad (`W_30 = 22.68 W`), while only `W`-TMA omits `q3 -> q0`; combined `132`-SM NVL wattmeter weights are **`(W_01 = 32.37 W, W_12 = 29.60 W, W_23 = 31.56 W, W_30 = 22.68 W, W_rot1 = 36.68 W total = 9.17 W/edge, W_id = 8.57 W total = 2.14 W/edge)`**. Zeroing `W_30` and overweighting `Rot1` by `3.3x` in `ab4ecba3` sacrificed `-0.41 W` of intra-quad `H30 + H12` WGMMA bitline savings (`dW_nvl = 1.922 W` vs `2.330 W`).
2. **Iso-Clock `TOPS/MHz` Jump in `e5603ba6` (`PR #1021`) vs Missing Multi-Warp `fence.acq_rel.gpu` Barrier Coherence**:
   - Comparing `TOPS / sm_clock_mhz_mean` across all 5 measured trials on `GPU-8d01096f` shows `e5603ba6` (`PR #1021`: 8-way `REDG.E.ADD` L2 atomic deserialization `16 -> 2` CTAs/cache-line, pure-UR `route_bytes` with `L12<4,4> R2UR 33 -> 13` and `L34<4,4> IG0..BRA 292c -> 272c`, Unified Warp-4 `Y1/Y3`, Front 8-line `Y1` cumulative epoch, `256T/128U` `DigestGr`, `TPOW_HEAD_START = 0x2c000u`, and `ldmatrix.x4` `Bmma128`) raised mean **`TOPS/MHz` from `0.91920` (`36f3bc11`) to `0.92421` (`+0.545%` = `+7.1 TOPS` iso-clock!)**.
   - However, `e5603ba6` ran at `T0 = 36.0 C` (`1,408.99 MHz`) AND removed `fence.acq_rel.gpu` from `par32_layer_barrier` (placing `fence.acquire.gpu` solely inside `if (tid == 0) { ... else { ... } }`, leaving warps `1..7`'s `st.relaxed.gpu.global` writes unordered before `tid == 0`'s barrier arrival and leaving warps `1..7`'s L1 lines un-invalidated on exit), elevating `53 C` board power to `368.09–368.95 W`.

---

## 2. Exact Changes Over `e5603ba6` (`PR #1021`)

1. **Restore Full Multi-Warp `.gpu`-Scope Barrier Coherence (`par32_layer_barrier` in `parc4_perm.cuh`)**:
   - Executes `asm volatile("fence.acq_rel.gpu;" ::: "memory");` across all `256` CTA threads immediately after entry `__syncthreads()` and before exit `__syncthreads()`, ensuring all 8 warps flush relaxed `.gpu` global writes (`MEMBAR.ALL.GPU`) before arrival and invalidate stale L1 lines (`CCTL.IVALL`) after release.
2. **Upgrade `TPOW_PAR32_MODE = 3` Persistent Solver to `75R` (`3 CTAs/SM`), `15.01M`-Load `dW_nvl = 2.330 W` (`sav_hw186 = 227.9859`) (`parc4_perm.cuh`)**:
   - Retains `e5603ba6`'s `ldmatrix.sync.aligned.x4.m8n8.shared.b16` `bmma_dist_128x128_and_4096` front-end and upgrades `par32_parc4_d4_persistent_kernel` (`256` threads, **`75` registers**, `32,768 B` static SMEM -> **`3` CTAs/SM = `396 >= 128` CTAs**, `0 B` stack/spills, `15.01 M` global loads/layer, `< 0.48 ms` GPU latency):
     - Second-price runner-up regret 4-cycle auction + 30-step `8 x 8` cyclic `D4` Viterbi chaining + exact `32 x 32` warp-Hungarian ring closure, followed by
     - Zero-gload, zero-barrier `128 x 128` SMEM Phase 6 polish: cyclic `D4` tree Viterbi, `D4`-coupled `2-opt` & `1`/`2`-quad `Or-opt`, and 34-round non-adjacent & 4-color adjacent exact `C(8,4) = 70 x 24` `8!` vertex re-partitioning.
   - Lifts **`sav_hw186` from `225.64` to `227.9859`** (`min_ch_hw = 225.1589`, `H01 = 293.8, H12 = 261.6, H23 = 293.2, H30 = 257.5, Rot1 = 145.3, Hid = 58.6`), raising modeled `132`-SM NVL power savings **`dW_nvl` to `2.3303 W`** (`+0.408 W` cooler than `ab4ecba3` and `+0.118 W` cooler than unpolished `MODE 3`).
3. **100% Untouched `e5603ba6` (`0.92421 TOPS/MHz`) Wave-56 Timed WGMMA & `ZEN8-WSTAT-DRAIN96` Host Pipeline**:
   - Keeps `amx.cpp`, `amx.h`, `amx_policy.h`, `embed_panel_v4.cuh`, `engine.cuh`, `schedule.cuh`, `tpow_device.cuh`, `tpow_solver.cu`, and `wire_layout.h` 100% identical to `e5603ba6`.

---

## 3. Offline Verification Summary

| Check | `e5603ba6` (`PR #1021`) | This Submission (`Wave-56` + `75R` `dW_nvl = 2.330 W`) |
|---|---:|---:|
| Timed WGMMA + Host Iso-Clock Efficiency | `0.92421 TOPS/MHz` (`+0.545%` vs `36f3bc11`) | **`0.92421 TOPS/MHz` (byte-identical timed SASS)** |
| Active Persistent Par32 Kernel (`CUDA 13.4` `sm_90a`) | `256T`, `80R`, `47,104 B` SMEM (`0`-`CCTL` bug) | **`256T`, `75R`, `32,768 B` SMEM (`3 CTAs/SM`, `fence.acq_rel.gpu`)** |
| All `57/57` `sm_90a` Kernels Stack / Spills | `0 B / 0 B` | **`0 B / 0 B`** |
| Global Loads / Layer & Init Latency | `~11 M` loads | **`15.01 M` loads (`init_med ~ 0.539 s`, `< 0.48 ms` Par32)** |
| `sav_hw186` / Worst-Chain `min_ch_hw` | `225.64 / ~221.8` | **`227.9859 / 225.1589` (`+2.35` / `+3.36` bits)** |
| `132`-SM NVL Modeled Savings **`dW_nvl`** | `2.212 W` (degraded by missing `fence`) | **`2.3303 W` (`H01=293.8 H12=261.6 H23=293.2 H30=257.5`)** |
| 4-Layer `0xA5`-Poisoned + Dirty Replay Bijections | — | **`8/8` PASS (`0` ASan/UBSan errors)** |
| Host Conformance (`tpow-tiny.json` & `tpow-v1.json`) | `8/8` & `8/8` PASS | **`8/8` & `8/8` PASS** |
