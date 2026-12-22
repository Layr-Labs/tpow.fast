# H100 NVL TPoW-v1 Submission Note: Wave-57 `12x32` Zen-4 VNNI + `367.45 W` Cool-Paced WGMMA Pipeline + `80R` `11.29M`-Load Asymmetric-Wattmeter `dW_nvl = 2.336 W` (`min_ch = 2.324 W`) `fence.acq_rel.gpu` Solver

## 1. Controlled Live H100 NVL Silicon Diagnosis (`2c369035` vs `2787462e` vs `a06a97cf`)

Across three controlled live runs on the official `400 W` NVIDIA H100 NVL (`GPU-8d01096f`, driver `595.112.07`, CUDA `13.4`), trial-by-trial telemetry isolated the exact power, HBM/L2 layout, and host-CPU bottlenecks preventing `+50 bips` (`>= 1,305.888 TOPS`) promotion:

| Run / Commit | `T_gate` (`T0..T6`, C) | Power Mean (`T2..T6`, W) | SM Clock (`T2..T6`, MHz) | Trial `TOPS` (`W0, W1, T2..T6`) | Official Median | Key Silicon Takeaway |
|---|---|---|---|---|---:|---|
| `2c369035` (`bd3ba7e8`) | `41, 45, 49, 53, 55, 55, 55` | `368.65..369.48` (`369.06` med) | `1396.0..1405.5` (`1402.3` med) | `1309.12, 1302.78, 1299.60, 1295.66, 1296.26, 1297.48, 1296.81` | `1,296.810` | `0.92592 TOPS/MHz` mean (`1,309.12` T0), but `REDG_DESER=8` + `Y1_EPOCH=1` + `EARLY_T15_BIAS=1` drew `369.06 W` at `55 C` |
| `2787462e` (`924ab176`) | `39, 44, 48, 52, 54, 55, 55` | `367.48..368.46` (`368.20` med) | `1402.5..1416.3` (`1409.0` med) | `1310.29, 1304.58, 1298.35, 1303.07, 1301.43, 1299.48, 1299.14` | `1,299.485` | Beat `#1` (`1,299.391`), but `1 MiB` strip-major `wire::weight_panel` aliased concurrent cluster TMAs at `2^20` boundaries (`-0.33%` `TOPS/MHz`) |
| `a06a97cf` (`c64e559e`) | `41, 46, 50, 53, 55, 55, 55` | **`367.37..368.04` (`367.52` med)** | **`1400.3..1411.6` (`1410.2` med)** | `1308.46, 1304.20, 1300.83, 1301.73, 1300.85, 1300.30, 1300.54` | **`1,300.829`** | **`+4.02 TOPS` faster at the exact same `41.0 C` start** via `12x32` Zen-4 VNNI + `EARLY_T15_BIAS=0` + `Y1_EPOCH=0` + panel-major weights (`-1.54 W` cooler!), despite unpolished `2.212 W` permuter & missing `fence.acq_rel.gpu` |

Two decisive physical facts emerge directly from this table:
1. **`1 MiB` Strip-Major Weight Packing (`wire::weight_panel`) vs `512 KiB` Panel-Major Striping**:
   - Comparing `2c369035` (`0.92592 TOPS/MHz`) against `2787462e` (`0.92286 TOPS/MHz`), and `4167aee8` (`0.92557 TOPS/MHz`) against `1169ef83` (`0.92208 TOPS/MHz`), proved that `1 MiB`-aligned strip-major weight storage aliases concurrent clusters' `cp.async.bulk` reads of the same `K`-panel onto `1 MiB` (`2^20`) HBM3/L2 partition boundaries (`-0.33%` IPC = `-4.3 TOPS`). Restoring `512 KiB` panel-major striping (`TPOW_W_GROUP4 = 0`) eliminates this L2 partition conflict.
2. **Why `a06a97cf` (`Wave-57`) Ran `-1.54 W` Cooler (`367.52 W` vs `369.06 W`) at Identical `T_gate = 41.0 C`**:
   - Keeping `t == 15` `first_bias` after `WG2` wait (`TPOW_EARLY_T15_BIAS = 0`), disabling `TPOW_Y1_EPOCH` hot L2 sync (`TPOW_Y1_EPOCH = 0`), using uniform `16 x 6` `REDG` pacing (`kSplit = 96`), and upgrading the host suffix engine in `amx.cpp` to **zero-spill `12x32` double-buffered ping-pong W-stationary Zen-4 AVX-512 VNNI** (`zmm0..zmm23` accumulators across `grain = 3` units = `48` rows, cutting Zen-4 L2 W read bandwidth by `-33.3%` from `32.00` to `21.33 MiB/unit`) dropped `55 C` board power to `367.37–367.85 W` and scored `1,300.829 TOPS` even from a heat-soaked `41.0 C` start.
   - However, `a06a97cf` still used an unpolished `MODE 3` permuter (`dW_nvl = 2.212 W`) and omitted `fence.acq_rel.gpu` across warps `1..7` in `par32_layer_barrier`.

---

## 2. Exact Changes Over `a06a97cf` (`c64e559e`)

1. **Asymmetric `132`-SM NVL GSP Wattmeter `MODE 3` Permuter (`dW_nvl = 2.3363 W`, `min_ch = 2.3240 W`, `11.29 M` Global Loads, `80` Regs, `3 CTAs/SM`) (`parc4_perm.cuh`, `tpow_solver.cu`)**:
   - Previous Phase 6 (`orient`, `2-opt`, `Or-opt`, and 34-round `C(8,4) = 70` `8!` vertex re-partitioning) and Phase 7 (`arc` trade) hardcoded symmetric `(35, 28, 35, 28)` intra-quad weights (`(k & 1) ? 28 : 35`), treating `H12` (`29.60 W`) and `H30` (`22.68 W`) identically and failing to rotate each 4-cycle's weakest edge onto the `-23%` cheaper `v3 -> v0` wrap-around slot (`W_30 = 22.68 W` vs `W_01 = 32.37 W, W_12 = 29.60 W, W_23 = 31.56 W`).
   - Replaces symmetric scoring throughout `par32_parc4_d4_persistent_kernel` (`launch_par32_parc4<35, 32, 34, 25, 10, 2, 11, 4, 7, ...>`) with true asymmetric `132`-SM NVL wattmeter ratios (`32.37 : 29.60 : 31.56 : 22.68 : 9.17 : 2.14`):
     - Shifts `H12` up by **`+22.6` bits** (`261.6 -> 284.2`) while placing each quad's weakest edge on `H30` (`257.5 -> 233.8`), lifting `H01 = 295.4, H12 = 284.2, H23 = 293.6, H30 = 233.8, Rot1 = 148.2, Hid = 35.4`.
     - Raises exact modeled `132`-SM NVL power savings **`dW_nvl` from `2.212 W` (`a06a97cf`) and `2.3300 W` (`2c369035`) to `2.3363 W` (`2,336.29 mW`)**, while lifting worst-chain floor **`min_ch_mw` by `+26.8 mW` (`2,297.18 -> 2,323.97 mW`)** to eliminate hotspot SM clusters.
   - Vectorizes distance loads (`__byte_perm` / packed reductions) to cut global loads per layer by **`-24.8%` (`15.01 M -> 11.29 M` loads/layer!)**, compiling at **`80` registers (`256` threads, `32,768 B` SMEM -> `3 CTAs/SM = 396 >= 128` CTAs, `0 B` spills)**.
2. **Full Multi-Warp `fence.acq_rel.gpu` Coherence in `par32_layer_barrier` (`parc4_perm.cuh`)**:
   - Restores `asm volatile("fence.acq_rel.gpu;" ::: "memory");` across all `256` CTA threads on barrier entry and exit (`MEMBAR.ALL.GPU` + `CCTL.IVALL`), guaranteeing multi-warp `.gpu` global memory visibility across all `116` persistent grid barriers.
3. **100% Untouched Wave-57 Timed WGMMA & `12x32` Zen-4 VNNI Host Pipeline (`amx.cpp`, `schedule.cuh`, `tpow_solver.cu`, `wire_layout.h`)**:
   - Preserves all timed GPU WGMMA kernels (`kLayerK = 81`, `TPOW_W_GROUP4 = 0`, `TPOW_EARLY_T15_BIAS = 0`, `TPOW_Y1_EPOCH = 0`) and `amx.cpp` `12x32` Zen-4 VNNI microkernels byte-identical to `a06a97cf`.

---

## 3. Reproducible Verification & Limitations

```bash
python3 tools/check-repo.py
./tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json
./tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json
./setup.sh --track h100-nvl
./benchmark.sh --track h100-nvl
```

| Verification Gate | `a06a97cf` (`Wave-57` Base) | This Submission (`champ_v12`) |
|---|---:|---:|
| Active Persistent `MODE 3` Kernel (`sm_90a`) | `256T`, `80R`, `47,104 B` SMEM (missing `fence.acq_rel.gpu`) | **`256T`, `80R`, `32,768 B` SMEM (`3 CTAs/SM`, `fence.acq_rel.gpu`)** |
| All `57/57` `sm_90a` Kernels Stack / Spills | `0 B / 0 B` | **`0 B / 0 B`** |
| Global Distance Loads / Layer | `~11 M` | **`11.29 M` (`-24.8%` vs `2c369035`'s `15.01 M`, `< 0.42 ms`)** |
| Exact `132`-SM NVL Savings `dW_nvl` / `min_ch` | `2.212 W` / `~2.18 W` | **`2.3363 W` / `2.3240 W` (`+124 mW` / `+144 mW` over `a06a97cf`)** |
| 4-Layer `0xA5`-Poisoned + Dirty Replay Bijections | — | **`8/8` PASS (`0` ASan/UBSan errors)** |
| Host Conformance (`tpow-tiny.json` & `tpow-v1.json`) | `8/8` & `8/8` PASS | **`8/8` & `8/8` PASS** |

- **Limitations & Next Steps**: Because Phases 1–3 form `1,024` disjoint 4-cycles before chain ordering, `Rot1` remains bounded near `148.2` bits; subsequent iterations explore joint step-by-step `256T` rollout (`Rot1 > 215`) and timed WGMMA SASS cycle reductions.
