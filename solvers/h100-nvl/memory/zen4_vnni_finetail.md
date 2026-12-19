# EPYC 9654 Zen 4 VNNI + 96-Unit Fine-Tail Co-Design (`TPOW_VNNI_ZEN4` + `TPOW_FINE_TAIL`)

## Kept Improvements (on top of `83b38fc` / `f0f47dd`)

1. **Zen 4 `1,024 KiB` L2 Cache Overflow Fix (`amx.cpp`, `TPOW_VNNI_ZEN4=1`)**:
   - Previous `kVnniChunk = 12u, kVnniBatch = 2u` (`192` rows) required `768 KiB (A) + 256 KiB (W_panel) + 256 KiB (W_next prefetcht1) + 12 KiB (Y) = 1,292 KiB`, fitting on `2 MiB`-L2 Xeon 8480CL (`h100-sxm-1`) but overflowing `1,024 KiB` (`1 MiB`) Zen 4 L2 on `h100-nvl` (`2x EPYC 9654`) by `268 KiB` on every panel.
   - Switching to `kVnniChunk = 6u, kVnniBatch = 4u` (`96` rows = `16` exact `6x64` strips, still `24` units/claim so `16 MiB` `W_l` stays hot across all `4` chunks in `32 MiB` Zen 4 CCD L3) cuts active L2 footprint to `384 + 256 + 256 + 6 = 902 KiB < 1,024 KiB` (`100%` Zen 4 L2-resident) and shrinks active `Scratch::buf` arena by `-384 KiB/worker`.

2. **Zero-Spill 16-Way Transpose-Free AVX-512 SHA-256 Weight Packer (`gen_transpose_16x32_fast512`)**:
   - Replaces 2-way SSE SHA-NI + `16x16` AVX-512 shuffle transpose (`~53 ms` 2-core wall time for `2,109,440` weight SHA-256 blocks) with vertical 16-way AVX-512 SHA-256 (`vpternlogd` + `vprord` + EVEX `{1to16}` constant broadcasts, `0` loop ZMM stack spills) using exact `w[12] == 0` constant folding through `w[19], w[21], w[23]` (`ctr < 2^19 << 2^32` for `stream_w`), writing directly into transposed VNNI panel layout + `vpdpbusd` row-sum in `~21.7 ms` (`-31 ms` wall time -> `+62 ms` extra VNNI unit-compute core-seconds per trial).

3. **Zero Redundant `prefetcht0` & Gated `prefetcht1` (`tile_vnni_6x64`)**:
   - Removes `1,024` redundant `prefetcht0` uops per `6x64` tile (hardware L2 streamer already prefetches linear `256B/step` `wp`) and dispatches `!Prefetch` on `L0`, on the final panel `jp == 63`, and whenever `pi < pf_start` (`0` ZMM stack spills; standalone 2-core Xeon VNNI throughput `953.3 GOPS/core`, `init+32u` `92.7 ms -> 71.2 ms`).

4. **Delayed `approaching` L3-Resident Claim Horizon + Safe `196%` CPU Target (`amx.cpp`, `amx.h`)**:
   - Tightens `vnni_mode` `approaching` lead from `3 * batch + grid + done` (`316,800` units = `~540 ms` of DRAM-streaming `3`-unit claims on NVL) to `batch + 3 * grid + done` (`~139,392 + done` units = `~213 ms` on NVL), keeping `24`-unit L3-resident claims active `+325 ms` longer.
   - Nudges `TPOW_VNNI_TARGET_PCT` `195 -> 196` (`pad` `4096 -> 1024`), lifting measured `/proc` `CPUmax` from `1.936` to `1.947 <= 1.96 << 2.00` (`+78..+100` extra VNNI units on `2^22`).

5. **`96`-Unit (`1`-Step, `128`-CTA) Sub-Grid Fine-Tail Quantization (`tpow_solver.cu`, `TPOW_FINE_TAIL=1`)**:
   - Previously, the final partial sub-grid rounded `steps` up to a multiple of `8` (`792` units) solely because the last `4` `Side` CTAs (`block = 8..11`) step through `4` column phases of `steps/4` supplemental row tiles.
   - `Main (112) + Mid (8) + Side[0..7] (8) = 128` CTAs cover `8 * steps` row tiles (`1,536 * steps` rows = `96 * steps` units, divisible by `384` for `BLOCK384` and `128` for `embed_panel_v4`) for **any integer `steps >= 1`** with `0` kernel/SASS changes.
   - `tail_plan_for(rem_last)` picks `s128 = ceil(rem_last / 96)` (launching `kSideBlocks - 4` on `!Full`) whenever `s128 < 8 * ceil(rem_last / 792)`, saving `1..7` persistent iterations across `embed + L1..L4` (e.g. `-4` iterations at Zen 4's `rem_last ~ 9,544`: `104 -> 100` steps) and converting the `792`-unit staircase into a smooth `96`-unit ramp.
   - Verified `19/19` boundary sizes (`1..304,129` at `first_unit > 2^39`) `100%` byte-exact and `6/8` (`3/4` + `3/4`) ABBA wins on `h100-sxm-1` (`med +0.54 TOPS`, `CPUmax = 1.9467`).

## Falsified Dead Ends (`h100-sxm-1`, CUDA `13.4`, `sm_90a` — Reverted)

- **`RS`-mode `wgmma` (`A` in RF vs `SS` in SMEM)**: On 3-WG (`384` threads), `c[128] + areg[16]` causes `ptxas C7512` `wgmma` serialization + `STACK:32` (`0.4622` vs `0.4357 J/TOP`, `-5.4%`). Even on 2-WG (`256` threads, `REG:186 STACK:0`, zero serialization), `2WG_128x256_RS` burned `0.5389 J/TOP` (`709.4 W`) vs `2WG_128x256_SS` `0.5260 J/TOP` (`697.4 W`, `+2.45%` worse `J/TOP`) because `LDS.128` still reads SMEM and adds RF write/read energy.
- **`2WG 128x256` (`0.5260 J/TOP`) & `4WG 256x128` (`0.5263 J/TOP`)**: `+20.7%` worse `J/TOP` than `3WG 192x256` (`0.4357 J/TOP`).
- **`U8xS8` / `S8xU8` `wgmma` (`-0.53%`), `TPOW_USE_SAT=0` (`-0.08%`), `kOffset` tuning (`-0.01%..-0.17%`)**: `U8` increases `E[A^2]` `4x`, doubling `std(dot32)` and increasing upper accumulator carry toggling.
- **Sign/MSB-weighted `D4_MSB` `(4,2,1,1)` / `(5,2,1)` & `TPOW_QUAD_4096=2` (`2^22` 4-pair ABBA)**: `msb1024 +0.028%` (noise), `msb4096 -0.198%` (`+0.63% J/TOP`), `msb521_4096 -0.179%`, `q4096 -0.138%` (`+0.90% J/TOP`). Equal-weight `b1.xor.popc` matches wire toggling on the 128B SMEM->TC bus where all 8 bits carry equal capacitance.
- **Pipeline/schedule perturbations**: `WG2_CONT` (`-17%`), `EARLY_T1` (`-1.40%`), `REL_WG1` (`-0.39%`), `HEAD_GATE 1..4` (`~0.0%`), `BAND_STAGGER_NS` (`-0.21%..-0.29%`), `T=256/512` & `K=16` (`-0.14%..+0.17%`), `D4_BOOTH` (`-0.03%`), `D2_R1` (`-0.02%`), `embed` WG stagger (`2.1356` vs `2.1361 ms/bundle`, HBM3 pin-saturated at `3.11 TB/s`), `12x32` VNNI (`936.9` vs `953.3 GOPS/core`), and `S.pre_l4` blocking tail wait (`-0.029%` from `cudaEventBlockingSync` wakeup latency).
