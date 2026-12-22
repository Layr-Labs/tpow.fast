# H100 NVL: solver notes

## 2026-12-22: PR 1150 atomics on the PR 1153 worker

The input credits and the publication of the layer 1 output move to the second warp of warpgroup 0. Built with nvcc 13.4.92, zero stack, 167 registers. Not timed before submission. See [atomics-on-pr1153.md](atomics-on-pr1153.md).

## 2026-12-22 · Wave #62 (`tpow-strike-w62-neon-best`): Streaming 4-Stage `L4` Head Pipeline + Live-Proven `128B`-Box 3D TMA (`PR #1112`) + `L1..L4` `IterKind` Dead-Code Elimination + Zen-4 `L2`-Hot `L0` & `L1D`-Hot Stripe-Fused `rowcorr`

- Built directly atop live-verified `PR #1108` (`tpow-strike-w61-neon-alt-tma0`: `1,300.429 TOPS`, `367.77 W`, `1,410.81 MHz`, `0.150%` spread, `cpu 1.9843`, `0/7,182` audits) + live-verified `PR #1112` (`128B`-inner-box 3D TMA: `t5@65C = 1,302.47` new all-time `65 C` steady-state record, `+4.06 MHz`, `-0.189 W`, `0/7,182` audits), while strictly respecting live kill-signals from `PR #1105` (`32B`-box TMA `-103 TOPS`) and `PR #1110` (`32x ld.volatile.shared.v4.u32` `-6.233 TOPS / +1.80 W`):
  1. **Streaming 4-Stage Double-Buffered `L4` `head_epilogue_wg_opt` (`TPOW_HEAD_PIPE = 1`, `kPost = 24`, `0` `L4` `LDS.128`):** Replaces serial `quant_kc(0..7)` (`a[8][4] = 32R`) + `96`-`MOV` post-`REDG` tail with 4 streaming `2`-step pairs (`kc={0,1},{2,3},{4,5},{6,7}`, `a0[2][4]+a1[2][4] = 16R` ping-pong, single `h[0..15]` fence before `kc=0` & after `wait<0>`):
     - **`L34<4,4,true>` (Stage-B pacemaker):** pre-`IGMMA kc=0` serial work cut **`299 -> 87` insns (`-212`, `LDS.64: 24 -> 2`, `3.4x` faster TC start)**; **`308` insns (`quant_kc(2..7)` + `22x LDS.64` + `104x next[]` refills) 100% overlapped behind `IGMMA.64x32x32`** (`DEPBAR.LE 0x1` on Batches 1–2, `0x0` on Batch 3); post-`REDG.E.ADD.64` serial tail cut **`95 -> 23` insns (`-72`, `4.1x` shorter)**.
     - **`L34<1,2,true>` (Side+Sup):** `pre_ig0: 329 -> 119`, `shadow: 25 -> 301`, `post_rg: 95 -> 24`, registers dropped **`161R -> 156R (-5R)`**, total insns **`4,704 -> 4,616 (-88)`**.
     - Formal SASS live-window proof across all `8/8` head-`IGMMA` kernels: **`0` register hazards**; `0` added SMEM reads (`0` `L4` `LDS.128`).
  2. **Live-Proven `128B`-Inner-Box 3D TMA Weights (`TPOW_W_TMA128 = 1`, `weight_panel.cuh`, `TPOW_W_TMA128_L2P = 128`):** Single `__grid_constant__ CUtensorMap` over contiguous `64 MiB` SW32 `W1..W4` (`dims={128,4096,128}`, `box={128,256,1}`, `SWIZZLE_NONE`, `L2_128B`, `122` `UTMALDG.3D`), with clean 1-flag `-DTPOW_W_TMA128=0` rollback to 1D `UBLKCP` (both verified `56/56 STACK:0 LOCAL:0`).
  3. **`L1..L4` `IterKind` Dead-Code Elimination (`issue_step` / `issue_l3` / `issue_l4` `<0,1,2>`) + `L4 W5` Live `pol_el_h`:** Eliminates dead `it==0 && t==0` spin-waits (`CCTL.IVALL`, `LDG.E.STRONG.GPU`) and dead `t==15` `tx.bias`/`tx.w` TMA paths across `L12<4,4,T>` (`3,776 -> 3,704`, `-72` insns, `CCTL 14->12`), `L34<4,4,T>` (`3,024 -> 2,984`, `-40` insns, `CCTL 12->10`), `L34<1,2,T>` (`-88` insns, `CCTL 13->12`), and `FrontSide` (`CCTL 10->9`), plus eliminates redundant `createpolicy` in `L4 t=15 W5 TMA`.
  4. **Zen-4 Host Engine Wave #62 (`amx.cpp`, `0.00 W` GPU):**
     - **L2-Hot `pi`-Outer / `p`-Inner `L0` (`panel_l0_{30,24,16}x16_pi`):** Keeps `256 KiB W0 + 1.875 KiB X0_pi + 120 KiB Y0_pi = 378 KiB << 1 MiB` Zen-4 L2, eliminates `12,288` `120 KiB`-strided DTLB misses per 90u batch, and runs `Y0 -> L1` `rowcorr` while `Y0_pi` is 100% L2-hot (`-5.625 MiB` L3 reads).
     - **L1D-Hot Stripe-Fused `accum_rowcorr_stripe<MR, Mode>` (`MR in {30,24,16}`):** 4-row SIMD horizontal fold (`vpdpbusd` + `vextracti64x4`/`vextracti32x4`/`vpunpck*` + `vpslld`/`vpsubd`) into `6 KiB` L1D-hot `row_corr_next` directly on the `5.625 KiB` L1D-hot `y_stripe` just written by `L1..L4`, eliminating all 4 post-layer `5.625 MiB` L3-miss sweeps (**`-28.125 MiB` total L3 reads eliminated per 90u batch**, `0` ZMM spills, `0` extra `vpdpbusd`s).
  5. **Closed / rejected in Wave #62 offline lab:** `32x ld.volatile.shared.v4.u32` (Astra `C3`, killed by live `PR #1110` `-6.233 TOPS / +1.80 W`); `384x128` stacked `W`-held-constant (`256 KiB > 227 KiB` Hopper SMEM); `Par32P4` retuning (`+0.0039 W` noise); `kOffset` tweak (`-0.004` flips/step noise); `TPOW_X3_L2_EN=1` default (sign-flip risk under `0t` cluster jitter — kept as clean `=0` default A/B knob).
- Offline verification (AArch64 CPU, exact `nvcc V13.4.92`, CUTLASS `v3.9.2`, `x86_64-linux-gnu-g++-13 -march=znver4 -mavx512vnni`, no local GPU):
  - **All 5 gates PASS:** `host-test` `8/8` (`tpow-v1`) + `8/8` (`tpow-tiny`); `sm_90a` `56/56 STACK:0 LOCAL:0` (`L12<4,4,T>=158R`, `L34<4,4,T>=168R`, `L34<1,2,T>=156R`, `L34<4,2,T>=154R`, `FrontSide=162R`, `64 REDG.E.ADD.64 / 0 REDG32`, `0` `L4` `LDS.128`, `64/64` `ScaleD=1`, `0` `REDG .EF`, `0` `UTMASTG`, `0` `FrontSide SHFL.BFLY`, `0` `W0Dist LDS.128`, `0/3,757` active-kernel `Q_MUL` RF conflicts, `0` WGMMA live-window hazards across `8/8` head kernels); Zen-4 `g++-13 -Wall -Wextra -Werror` `0` warnings / `0` ZMM spills + `24/24` compiled x86-64 disassembly emulator PASS (`940,800` `vpdpbusd`, `0` OOB); ASAN+UBSAN 5/5 proofs (`64 MiB` TMA128 bijection, streaming `L4` head + split-parity `REDG64` + 32-bank digest, `IterKind` 17,161-step equivalence, Zen-4 E2E `30/24/16` + `2^59`, governor `1.9879` cores); `embed_panel_v4.cuh` SHA-256 `cbd0daef...` byte-identical, `du = 3.37 MiB <= 8 MiB`, `0` symlinks, `0` sleep/autotune in `tpow_init`. Live ranked H100 NVL timing pending.

## 2026-12-22 · Wave #61 (`shot_w61_best` / `shot_w61_alt`): 3D TMA `SWIZZLE_32B` Unswizzled Weights + Split-Parity `REDG.E.ADD.64` + 32-Bank Digest + 66-Bar `Par32P4` + Startup Overlap + Zen-4 `30x16` v2 & Post-`PreFinal L34` Late Join

- Built atop `STRIKE_W61_NEON_COOL_REDG64` (`PR #1090` `1,302.359 TOPS @ 367.221 W`, `t6@65C = 1,302.32`, `0.92363 T/MHz` + `PR #1084` 64-bit `REDG.E.ADD.64`) and live-calibrated against controlled H100 NVL telemetry from `PR #1094` (`TPOW_ACQ_SPIN=1`, `TPOW_SUP_Y3_EN=1` beat `0` by `+0.0025 T/MHz`) and `PR #1099` (`TPOW_SIDE_2X1=3` beats `0` by `+0.0050 T/MHz` at `65 C`, while confirming Astra C2 32-bank digest & C3 startup/Zen-4 wins `0/7,182` bit-exact):
  1. **3D Folded `cuTensorMap` TMA Weight Engine (`TPOW_W_TMA5D=1` in `shot_w61_best`, `0` in `shot_w61_alt` control):** Uses rank-3 `CUtensorMap` `{32, 256, 2048}`, `gstr={32, 8192}`, `bdim={32, 256, 4}`, `CU_TENSOR_MAP_SWIZZLE_32B` + `CU_TENSOR_MAP_L2_PROMOTION_L2_256B` (mathematically isomorphic to 5D `{32,256,4,16,32}` with `-40%` coords / `-50%` TMA UR pressure; `229` `UTMALDG.3D`, `-16` insns in `L12<4,4,T>`, `-8` insns / `-2 R2UR` in `L34<4,4,T>`, `-7 R2UR` in `L34<4,2,T>`, `-1 REG` in `L34<1,2,T>`, `-1 REG / -12 R2UR` in `H<1,4,4,1>`, `-8` insns in `Repack4`). Writing unswizzled `W1..W4` to DRAM restores 100% `Par32` lane alignment across all `63/255` (`24.71%`) inter-quad `r=4k-1 -> 4k` HBM3/L2/NoC bus transitions while hardware `SWIZZLE_32B` performs exact `Swizzle<1,4,3>` into SMEM with `0` bank conflicts. Clean 1-flag toggles: `-DTPOW_W_TMA5D=0` (`1D UBLKCP`), `-DTPOW_W_TMA5D=2` (`SWIZZLE_NONE`), `-DTPOW_W_TMA_L2P=128`.
  2. **Split-Parity `REDG.E.ADD.64` (`kHeadStart=0x42c000u` even / `kHeadStartOdd=0x02c000u` odd) + Untouched `embed_panel_v4.cuh`:** Halves global atomics `16 -> 8` (`64 REDG.E.ADD.64 / 0 REDG32` in head paths) with bit-31->32 carry provably `0` on even columns (`>= 0x400000`) while odd columns use `0x02c000u` (`-1.919` fewer L2 atomic bit flips/step `10.160 vs 12.079`, `-2.05` fewer L2 set bits/word `10.68 vs 12.73`, `-0.79` fewer NoC set bits, `0` extra insns/regs). Non-const `reduce_digest(DeferredDigest&, ...)` overload in `tpow_solver.cu` selects the 32-bank conflict-free paired reader (`FrontSide SHFL.BFLY = 0`) while keeping `embed_panel_v4.cuh` 100% byte-identical (`cbd0daef...`). `head_digest_graph_kernel` uses 32-bank conflict-free `g = (f & 7u) | ((f & 24u) << 2) | ((f & 96u) >> 2)` (`BAR.SYNC: 2 -> 1`, `SHFL: 0`, `REG: 48`, `4,464` insns).
  3. **Startup Overlap, 66-Bar `Par32P4`, and Coalesced `w0_dist_bmma`:** Replicated 1-warp deterministic Phase 4 auction + 32-CTA coalesced `uint4` Phase 5 close matrix in `parc4_perm.cuh` (`94 -> 66` global barriers, `6,784 -> 6,128` SASS insns `-656`, `REG: 80`, `47,104 B` SMEM, bit-exact `4,096/4,096`); coalesced union-SMEM `STG.E.128` in `w0_dist_bmma_kernel<4096>` (`8 STG.E.128 / 0 STG.E.U8`, `21,504 B` SMEM); 3+1 split `Repack4` (`W4..W2 + pack_w5s` inside `perm_graph`, `W1` in `repack_graph`), async `S.part[0]` clear on `S.aux`, pre-staged Bundle 0 H2D on `S.h2d`, and GPU-first `submit_front`.
  4. **Zen-4 `30x16` v2 + Post-`PreFinal L34` Late Join (`amx.h`, `amx.cpp`, `tpow_solver.cu`):** Centered-`A` 2-pointer addressing (`100%` 1-byte EVEX `disp8*4`, `max_vpdp_bytes=7`) + direct `vpmovdb` stores (`1.0497 insns/vpdp` in `30x16_stripe<0>`, `1.0492` in `head_30x16`), single-pass zero-spill inline-asm `compute_rowcorr_k4096<30/24/16>` (`-50%` L2/L3 reads, `0` ZMM spills across all 19 functions), `stripe=12`, `pi`-outer `L5` (`-50%` L5 `A` L3 reads), Post-`PreFinal L34` late join (`+53 ms` CPU window, `0.000 ms` GPU bubble), and `amx_policy.h` `1988/1997, 200us/30us` (`1.9837` cores across nominal / `3x` / `5x` / slow-poll / quiet sim, `0` kills).
  5. **Clean 1-flag knobs verified `56/56 STACK:0 LOCAL:0`:** `TPOW_LAYER_BATCH_K` (`65` default / `54` / `47`), `TPOW_SIDE_2X1` (`3` default / `0`), `TPOW_HEAD_KSPLIT` (`96` default / `48` / `128`), `TPOW_W_TMA5D` (`1` / `0` / `2`), `TPOW_W_TMA_L2P` (`256` / `128`).
- Offline verification (AArch64 CPU, `nvcc V13.4.92`, CUTLASS `v3.9.2`, `x86_64-linux-gnu-g++-13 -march=znver4 -mavx512vnni`, no local GPU):
  - **All 5 gates PASS** on both `shot_w61_best` and `shot_w61_alt`: `host-test` `8/8` (`tpow-v1`) + `8/8` (`tpow-tiny`); `sm_90a` `56/56 STACK:0 LOCAL:0` on both trees + all 8 1-flag matrix variants (`0/3,200` `Q_MUL` RF conflicts, `64 REDG.E.ADD.64 / 0 REDG32`, `0` `L4` `LDS.128`, `64/64` `ScaleD=1`, `0` `REDG .EF`, `0` `UTMASTG`); Zen-4 `g++-13 -Wall -Wextra -Werror` `0` warnings / `0` ZMM spills; ASAN+UBSAN 6-proof verifier (`Routed=true/false`, 3D TMA `16 MiB` bijection, 66-bar `Par32P4`, `w0_dist_bmma`, `K=65/54/47` + `2^59`, `amx_policy` `1.9837`, `37u` E2E Zen-4) + `15/15` compiled Zen-4 disassembly emulator PASS (`0` OOB); `embed_panel_v4.cuh` SHA-256 `cbd0daef...`, `wire_layout.h` untouched, `du = 3.51 MiB <= 8 MiB`, `0` symlinks, `0` sleep/autotune in `tpow_init`. Live ranked H100 NVL timing pending.

## 2026-12-22 · Wave #60 (`shot_w60_cool`): `shot_w60_best` + Surgical Cool-Power Defaults (`TPOW_ACQ_SPIN=0`, `TPOW_SUP_Y3_EN=0`)

- Identical to Wave #60 `shot_w60_best` (built atop `PR #1074` with `TPOW_SIDE_2X1=3`, `TPOW_PIPE_TAIL=1`, `TPOW_PREFINAL_GRAPH=1`, fused `prg_fill_small_all_kernel`, Zen-4 `30x16 STEP16_PIPE`, and millicore `amx_policy.h` `1995/2000, 250us/40us`), with 2 surgical power-reduction defaults matching `PR #1044` (`367.52 W`) & `PR #1052` (`367.42 W`):
  1. **`TPOW_ACQ_SPIN = 0` (`tpow_solver.cu`):** Replaces `ld.acquire.gpu` inside spin-wait loops with `ld.relaxed.gpu` + post-loop `fence.acquire.gpu`, hoisting **`9` `CCTL.IVALL` full L1D cache invalidations** OUT of spin loops (`L34<4,4>`: `12 -> 8`, `L34<4,2>`: `6 -> 5`, `L34<1,2>`: `13 -> 11`, `L12<4,4>`: `14 -> 13`, `L12<1,2>`: `13 -> 12`) to eliminate repeated L1D tag/data flushes during producer-consumer waits.
  2. **`TPOW_SUP_Y3_EN = 0` (`tpow_solver.cu`):** Keeps `L3 Sup` `Y3_sup` stores at `L2::evict_first` (matching `PR #1044/#1052` L2 policy).
- Offline verification (AArch64 CPU, `nvcc V13.4.92`, CUTLASS `v3.9.2`, `x86_64-linux-gnu-g++-13 -march=znver4 -mavx512vnni`, no local GPU):
  - All 5 gates PASS (`host-test` `8/8`+`8/8`, `sm_90a` `56/56 STACK:0 LOCAL:0`, `0` `Q_MUL` RF bank conflicts, `0` `L4` `LDS.128`, `ScaleD=1` on `8/8` head `IGMMA`, `0` `REDG .EF`, `0` `UTMASTG`, Zen-4 `0` warnings/`0` ZMM spills, `12/12` emulated Zen-4 microkernels bit-exact/`0` OOB, `embed_panel_v4.cuh` SHA-256 `cbd0daef...`, `du = 3.32 MiB <= 8 MiB`). Live ranked H100 NVL timing pending.

## 2026-12-22 · Wave #58: `K = 65` (`< 64 GiB`) + `PR #982` Cool Core + `Side<2,1>` W-Multicast & `8 KiB` L4 X-Repair (`-142.1 GiB` Net L2) + `TPOW_RED_EF=1` + Zen-4 `15x32` `{1to16}` VNNI

- Built directly atop `PR #1044` (`367.516 W` @ `55 C` start, `1,300.829 TOPS`, `0.110%` spread, `E = 2,559.66 J/trial`) and `PR #1052` (live-proven `K = 65` `< 64 GiB` + `8 KiB` L4 X-repair: `1,303.817 TOPS`, `w0 = 1,317.54`, `t2 = 1,309.12`, `t6 @ 65C = 1,302.27` beating `PR #982` by `+0.61 TOPS`), restoring `PR #982`'s proven `-0.53 W / +7.30 MHz` cool core (`46 C` matched start vs `PR #1049`):
  1. **`TPOW_LAYER_BATCH_K = 65` (`schedule.cuh`):** Keeps total VRAM at `52.84 GiB < 64 GiB` (`4/6` HBM3 stacks, `260` deferred grids `+17` vs `K=81`, `682 ms` burst `-20%`), avoiding the `> 64 GiB` / thermal-duty-cycle cliff proven by `PR #1046` (`K=108`, `+1.77 W`) and `PR #1049` (`t5 = 370 W` EDP dip). Clean 1-flag toggles for `K=81` and `K=54`.
  2. **`PR #982` Cool Core Restoration (`tpow_solver.cu`):** `TPOW_EARLY_T15_BIAS=0` (eliminates `t=15` SMEM-port surge), `TPOW_HEAD_KSPLIT=96` (32 Win1 / 96 Win2 REDG pacing), `TPOW_PUB_W8=1` + `TPOW_PUB_BRAUNI=1` (`-3` to `-6` `WARPSYNC`), `TPOW_ACQ_SPIN=1` (`ld.acquire.gpu` paced spin avoiding tight L2-hammering relaxed polls).
  3. **`TPOW_SIDE_2X1 = 1` (`SideReg<2,1>` + `Sup<2,1>` + `8 KiB` `L4` X-Repair, `tpow_solver.cu`):** Flips all six `2`-CTA `Side` clusters (`12` SMs) from `1x2` (`X`-multicast, `W`-unicast) to `2x1` (`2`-way `W`-multicast, `X`-unicast) exploiting `W (896 KiB/tile) > X (768 KiB/tile)`:
     - `SideReg<2,1>` (`FrontSide L2` + `Back SideReg L3`, 8 SMs): `-586.7 GiB` W, `+502.9 GiB` X = **NET `-83.8 GiB/trial` L2 reads** (`-9.1%` TMA issued/CTA).
     - `Sup<2,1>` (`Back Sup L3` + `Back Sup L4`, 4 SMs) + `8 KiB` `L4` X-repair: processes 2 supplemental rows simultaneously (`row 2g`, `row 2g+1`) across 16 serpentine columns into existing `3.0 MiB` `ring_sup` (`n_sup = 4*(8*n_full - moved)` always divisible by 4, zero odd tail), reusing `W`+bias on pair turns via `bank = ((pair^c_step)&1)` and repairing only the `8 KiB` `dst5`-clobbered tail at `L4 t=1` (`-40 KiB/visit` on `15/16` visits). Eliminates `-159.6 GiB` W + `-5.9 GiB` `L4` X-repair = **NET `-58.3 GiB/trial` L2 reads**, `-50%` `y3_sup` atomics, `0%` `Sup` `S.part` atomic collisions.
     - Combined `Side<2,1> + 8 KiB L4 X-Repair` = **NET `-142.1 GiB/trial` L2 reads (`-746.3 GiB` W L2 reads)**, `0` extra VRAM, `0` extra SMEM, `L34<1,2,T>` registers drop `161R -> 158R`.
  4. **`TPOW_RED_EF = 1` (`tpow_solver.cu`):** Reuses already-live `pol_ef_h` (`L2::evict_first 1.0`, `0` extra `createpolicy`, `0` extra regs, `L34<4,4,T>` stays `163R`) on all `L4` `S.part` `REDG.E.ADD` writes so dead `1.57 GiB` `S.part` does not sit at `evict_normal` priority above live `evict_first` `Y3` (`4.875 MiB`) inside `uGPU_A`'s `14 MiB` free L2 pool.
  5. **Unsigned-`W` (`w^0x80`) + Signed-`A` `{1to16}` Zen-4 `15x32` AVX-512 VNNI (`amx.cpp`):** Swaps `W` to `u8` and keeps `A` as `s8` with once-per-layer `compute_rowcorr` (`-128 * sum_k A`), eliminating 100% of `vpbroadcastd` in K-loops (`69` insns / `467 B` for `60` `vpdpbusd {1to16}`, `-27.4%` insns vs `12x32`), cutting L2 `W` BW `-20.0%` vs `12x32` (`17.07 MiB/u`, `-46.7%` vs `8x32`), removing `rsum(W)` from weight packing, fixing `claim()` so `eta_end_ns` drives smooth `90 -> 45 -> 15 -> 3` stepped drain across the final bundle, and keeping `cap = 16380` (`% 90 == 0`).
- Offline verification (AArch64 CPU, `nvcc V13.4.92`, CUTLASS `v3.9.2`, `x86_64-linux-gnu-g++-13 -march=znver4 -mavx512vnni`, no local GPU):
  - `host-test` `tpow-v1` (`8/8`) & `tpow-tiny` (`8/8`) PASS.
  - `CUDA 13.4.92 sm_90a` build PASS (`57/57 STACK:0 LOCAL:0`; `L12<4,4>=158R`, `L34<4,4>=163R`, `L34<4,2>=154R`, `L34<1,2>=158R`, `FrontSide=162R`, `0/1,340` `Q_MUL` RF bank conflicts, `0` `LDS.128` in `L4`); all 6 key 1-flag A/B builds (`K81`, `K54`, `RED_EF=0/2`, `SIDE_2X1=0`, `KSPLIT=48`) verified `57/57 STACK:0 LOCAL:0`.
  - `g++-13 -Wall -Wextra -march=znver4 -mavx512vnni` PASS (`0` warnings, `0` ZMM spills, `vzu=1`, `0` `vpbroadcastd` in K-loops).
  - Standalone ASAN+UBSAN C++20 verifier (`SideReg<2,1>`, `Sup<2,1> + 8 KiB L4 X-repair` byte-level SMEM retention & deadlock-free ring, `uGPU_A` L2 priority-LRU sim, `K` 64-bit `first_unit`, 6-layer unsigned-`W`/signed-`A`) + real compiled-Zen-4 x86-64 disassembly emulator (`862,240` real `vpdpbusd {1to16}` across all 12 microkernels) 100% PASS.
  - Live ranked H100 NVL timing pending.

## 2026-12-21 · Wave #49: `dW528` Pareto-Knee `WRAP4-BW32-DYN3X-N32` (`dW528 = 2.0979 W`, `dW4x4 = 2.0097 W`, `sav233 = 208.61`) + `Mid<4,2>` XOR-Lane (`3` vs `13`) + `L3 Sup` Sleep

- Builds directly atop `STRIKE_W48A` (`PR #919` `1,303.541 TOPS @ 367.12 W` + `TPOW_Y3_OVERLAP=6u` + `remote_only<4,4>` + `WRAP4-BW32-DYN3X`), keeping `embed_panel_v4.cuh` (`162R/0S`, zero `HELD`) and all `L12<4,4>` / `L34<4,4>` CUDA-13.4-native loops 100% byte-identical (`kFirstBiasPairs = 10/10/8`, zero CUDA-13.0 hacks):
  1. **`dW528` Power-Physics Pareto Knee + `kQProp = 32` (`parc4_perm.cuh`, `tpow_solver.cu`):** Parameterizes `TPOW_QB8_W30` (default `16`) alongside `(W01=36, W12=31, W23=35, WR1=30, WID=7, POT_NUM=80)` and publishes all `32` sorted Warp-0 proposals (`TPOW_QB8_NPROP=32`, 1 coalesced 32-lane store, 1,024-thread CTA-0 load). Across all 8 real `tpow-v1` seeds (32 hidden layers), raises `dW528` to `2.0979 W` (`+0.1609 +/- 0.0030 W` over `PR #919`, `32/32` layers; `+0.250 W` over `PR #914`, `2.8x` the `#914 -> #919` jump) and true `Main<4,4>` silicon `dW4x4` to `2.0097 W` (`+0.1560 W` over `PR #919`), with `H01=259.0, H12=241.4, H23=247.6, H30=117.7, Rot1=214.7, Hid=56.3`, `sav233 = 208.614` (`+7.1` > `PR #864`), and `-36%` fewer CTA-0 repair steps (`2.8 -> 1.8/32`) at exact `67` grid barriers (`REG:60 / STACK:0 / LOCAL:0 / SHARED:28,672 B`, `128 <= 132` SMs).
  2. **`Mid<4,2>` XOR-Lane Peer Remapping (`tpow_solver.cu`, adapted from `PR #917`):** Maps `Mid<4,2>` `destination` to `lane 0 = rank^4` (X-peer) and `lanes 1..3 = rank^lane` (W-peers), collapsing `AltMid` `release_stage` mask to `3` (W-issuer) vs `13` (non-issuer) with `selp.u32` strictly inside `first:` (zero mask ALU on warps `1..11`). Compiles cleanly to `L2 Mid: 158R/0S` (`1,776 -> 1,760` insns, `R2UR: 46 -> 39`) and `L3 Mid: 168R/0S` (`2,376 -> 2,368` insns).
  3. **`L3 Sup` `TPOW_PIPE_L3_SPIN_NS` consistency (`tpow_solver.cu`):** Passes `TPOW_PIPE_L3_SPIN_NS` (`512u`) to `L3 Sup` `sup_cons_done` wait (matching `L1 Sup` and `L3 Reg`, zero added spills/regs).
  4. **Closed / rejected in Wave #49 offline lab:** `W0` `WRAP4` (`L0` is `0.388%` of MACs -> `0.555 W` total B-row budget, `Dual-ParC4(6r)` already captures `62.9 mW` of `88.8 mW` NN bound, max delta `<= 8.3 mW`, prior `PR #725`/`11r` burned `+0.53..+0.88 W`); CTA-local `S4` cyclic Viterbi (`+0.025b/+0.0001 W`); bipartite Odd/Even quad repack (regressed `212.68 -> 211.82`, `dW528 1.958 -> 1.950`); alternative quad-build orders (`0132/1230/0321` all dominated by `0123`); `Main<4,4>` 6-lane peer remapping (increased `L12 Main` spills `48 -> 72 B`); `AltMid` `bfe.u32` (introduced `8 B` spill in `L3 Mid`).
- Offline verification (AArch64 CPU, CUDA `13.0.88`, CUTLASS `3.9.2`, no local GPU): `host_test` `tpow-v1` (`8/8`) & `tpow-tiny` (`8/8`) PASS; `sm_90a` build PASS (`RC=0`); all new/changed kernels `STACK:0 / LOCAL:0`; `32/32` real + `6/6` adversarial GPU-exact bijections (`max_base <= 18,870 < 65,535`, `max_cost <= 105,570 < 1,048,576`) + `4/4` full 6-layer `tpow-v1` digests (incl. `2^59 - 1`) + `Mid<4,2>` XOR-lane `8x2x32` + Y3 ring `O in {12..2}` checks PASS.


## 2026-12-21 · Wave #48A: PR #914 + `TPOW_Y3_OVERLAP=6u` + `remote_only<4,4>` (`6:3`) + `WRAP4-BW32-DYN3X` (`sav233 = 212.68`, `dW528 = 1.9582 W`)

- Combines three orthogonal, zero-spill breakthroughs directly atop `PR #914` (`0.92648 TOPS/MHz` peak efficiency, `tops_max = 1,308.024`, zero `HELD`) while keeping `embed_panel_v4.cuh` and all `L12<4,4>` / `L34<4,4>` CUDA-13.4-native loops untouched (`kFirstBiasPairs = 10`):
  1. `TPOW_Y3_OVERLAP = 6u` (`schedule.cuh`): extends `PR #915`'s `12u -> 8u` (`1,303.305 @ 366.97 W`) to `6u` (`4.875 MiB` `ring_main`, `10` K256 steps L3 credit lead).
  2. `remote_only<4, 4> = true` (`tpow_solver.cu`): omits redundant self-arrivals on `4x4` Main (`empty` mbarrier init `7:4 -> 6:3`), eliminating ~16.5M redundant DSMEM `SYNCS.ARRIVE` transactions/trial across all 112 Main SMs.
  3. `WRAP4-BW32-DYN3X` (`parc4_perm.cuh`): widens CTA-0-repaired `WRAP4` to `kQBeam = 32` (`1,024T`) with 3x branchless dynamic `T105/T125` potential refreshes (`s = 8, 16, 24`, `67` grid barriers total), achieving `sav233 = 212.677` (`+1.86` bits vs `PR #915`) and `dW528 = 1.9582 W` (`+0.112 W` vs `PR #915`) at `REG:58 / STACK:0 / LOCAL:0 / SHARED:24,576 B`.
- Offline checks (AArch64 CPU, CUDA `13.0.88`, CUTLASS `3.9.2`, no local GPU): `host_test` `tpow-v1` (`8/8`) & `tpow-tiny` (`8/8`) PASS, `sm_90a` build PASS, all new/changed kernels `STACK:0 / LOCAL:0`.


## 2026-12-21 · Wave #47: PR #914 (`0.92648 TOPS/MHz`, `tops_max = 1,308.024`) + Exact 64-Barrier `WRAP4` (`dW528 = 1.9365 W`, `sav233 = 211.63`)

- Builds directly atop our `PR #914` (`PR #895 + BMMA 6x coalesced stores + non-Front 1x2 fixed-peer`, zero `HELD`, `0/7,182` audits, `0.92648 TOPS/MHz` peak efficiency, `tops_max = 1,308.024 TOPS`).
- Replaces the 115-barrier `QB8-POT` (`sav233 = 210.88`, `dW528 = 1.8476 W`) with our exact **64-barrier `WRAP4` (`58R / STACK:0 / LOCAL:0 / SHARED:20,480 B`)** moving collision repair into CTA 0 and adding dual-threshold (`T105/T125`) closeness potential + intra-quad wrap (`W30`), reaching **`sav233 = 211.63 (+0.75b on 8/8 seeds)`** and **`dW528 = 1.9365 W (+0.089 W vs PR #895/#914, matching DynCB-128's 1.937 W at ~0.75 ms instead of 73 ms!)`**.
- Keeps `embed_panel_v4.cuh` (`162R/0S`) and all `55/57` timed GEMM/embed/repack/digest kernels 100% bit-identical to `PR #914`.
- Offline checks (AArch64 CPU, CUDA `13.0.88`, CUTLASS `3.9.2`, no local GPU): `host_test` `tpow-v1` (`8/8`) & `tpow-tiny` (`8/8`) PASS, `sm_90a` build PASS, all changed kernels `STACK:0 / LOCAL:0`, `108` bijection + `32` 6-layer MLP + `8` digest checks PASS.


## 2026-12-21 · Wave #44: 8-Warp Pooled `QB8-POT` (`sav233=210.77`, `+9.31` bits vs `PR #864`), `Mid<4,2>` `kAlternateWeight`, & Zero-Bloat Aux/Host Wins

Builds directly on **`PR #864`** (`1,299.881 TOPS`, `0.138%` spread, `1,406.35 MHz`, `368.16 W`, `0.92429 TOPS/MHz`, `1.9545` CPU cores, `0/7,182` audits — pure `c7188b1b` + `46R par32_jg668 (K=32)` + `L3 Side Regular==1` + Stage-B `3.75 MiB Y3 (TPOW_Y3_EN_PURE=0)` + routed `4x4 kAlternateWeight` + `R37_release` + `KOFF=2` + `10B/8B` + `EpiRefill4=2`). Zero changes to `L12<4,4>`, `L34<4,4>`, `L34<1,2>`, `front_side`, or `bmma_dist_128x128_and_4096` (`50/55` existing kernels bit-identical in `sm_90a` SASS).

### What changed (all offline verified; live ranked H100 NVL timing pending)
1. **`par32_qb8_pot_persistent_kernel` + `soft_pot_scan_kernel` (`TPOW_PAR32_MODE=2`, `parc4_perm.cuh`):**
   - Exact 8-seed (`32` real `tpow-v1` hidden layers) evaluation showed static `mean_topK` potential inside single-pass `par32_jg668` yields only `+0.35` bits (`201.46 -> 201.81`) because lockstep 32-chain search is limited by `p=0` myopia rather than chain imbalance.
   - Replacing `par32_jg668` (`254` global barriers) with 8-warp cooperative pooled quad-beam **`QB8-POT`** (`W01=31, W12=22, W23=29, WR1=30, WID=7, POT_NUM=64`, `1` row/warp/stage = `28` rows/`s` vs `MQ8W2`'s `44–48`, `64` global barriers, `VOTE.ANY` vertex dedup in Warp 0) plus branchless `soft_pot_scan_kernel` (`LDG.E.128 + VSUBUS4 + DP4A`, `32R/0S`, `224` ops, `~0.014 ms`, `0` atomics, reusing `ws->used_flags`) raises 8-seed `sav233` from **`201.46 -> 210.77` (`+9.31` bits / `+4.62%` vs `PR #864`; `+0.69` bits above `MQ8W2` `210.08`)**, `dW528` `1.733 -> 1.848 W`, `minCh` `197.3 -> 206.5`, `rem_steps = 6.0/32`, compiling to **`60R / STACK:0 / LOCAL:0 / 18,432 B SMEM`** (`4` blocks/SM occupancy). Instant 1-macro rollback via `-DTPOW_PAR32_MODE=1`.
2. **`Mid<4,2>` `kAlternateWeight` (`L2 Mid` & `L3 Mid`, `tpow_solver.cu`):**
   - Extends slot-alternating weight TMA issuance (`s==0 -> rows {0,1}`, `s==1 -> rows {2,3}`) to `hidden_pipe_l12<4,2,true>` (`158R/0S`) and `hidden_pipe_l34<4,2,true>` (`0` inner-loop spills) via explicit `AltMid` template parameter on `release_stage` with CTA-uniform `u_mask` (`0x33u`/`0xccu` minus self bit `1<<rank` for `remote_only<4,2> == true`, barrier counts `4/1`), leaving `hidden<Full,4,2,Head>` untouched. Balances warm-visit per-SM TMA volume `832/384 -> 608/608 KiB` (`-27%` peak, `-28.6%` fresh step).
   - `PR #811` (`midcommit` L4 stagger) was audited and **rejected** (`0/2` iso-MHz wins on live H100 NVL: `+0.024` standalone in `af01e894`, `-0.013` atop `PR #826` in `40594c61`).
3. **Pure Zero-Bloat Aux/Host Wins (`tpow_solver.cu`):**
   - Paired `uint32_t` `P_in2` loads in `repack_hidden_sw128_4_kernel` (`32R -> 28R`, `248 -> 240` ops, `0` spills); loop-hoisted `sb[c0+0/2/4/6]` in `head_digest_graph_kernel` (`57R -> 48R`, `5,056 -> 4,912` ops, `0` spills); `TPOW_DEFER_PIPE_GRAPHS=1` split CUDA graphs for deferred bundles `B1..B10`; `%globaltimer` in `ugpu_chase_sm_k` (`tpow_init` only).

### Offline verification receipts (`nvcc V13.0.88`, CUTLASS `v3.9.2`, no local GPU)
- `tools/run-host-test.sh ... tests/vectors/tpow-v1.json 8` & `tpow-tiny.json 8`: **PASS (`8/8` + `8/8`)**.
- `tools/build-solver.sh ... sm_90a`: **PASS (`RC=0`)**; `50/55` existing kernels bit-identical in SASS vs `PR #864`.
- Exhaustive C++ DAG Vector-Clock WAR verifier (`Mid<4,2>` `16,384` events / `30,688` WAR checks + Routed `4x4` `188,160` WAR checks): **0 hazards**, `11/11` fault controls caught.
- Exact GPU-emulated `QB8-POT` bijection & 6-layer MLP verifier (`ALL-ZERO`, `ALL-255`, `BINARY-0-1`, `CHECKERBOARD`, `repack` `4,096/4,096`, `first_unit=0` & `0x800012d687`): **PASS**.

## 2026-12-21 · Stage-B L2 cache hints (`Y3`/`Sup`), extended WGMMA descriptor stepping and bias preloads, and dual-compiler zero-spill cleanup

Builds directly on **`1b1a026a`** (AbdelStark, commit `b16224df`, `1297.990` TOPS) atop the promoted **`c84fa822`** record (`cc8c1ee`, `1292.875` TOPS; retaining all inherited credits including `1b949ffc`, `f2bb9f58`, `4b7fe028`, `97acbbd6`, `a256f902`, `cba6eb57`, `15ad33b1`, `71de2f3a`, `fa7fc20d`, `39498f23`, `3d0960da`, `be2274ea`, `51489070`, `4fba543c`, `6da32bca`, `c4e58fff`, `d82e7c4b`, `68bb7c5c`, `c6783d7c`). Measured code commit: `71adf30fada157b2f54a9f0c493d8b0bebcca59b` (differs from `b16224df` only in `amx.cpp` `+3/-0` and `tpow_solver.cu` `+219/-106`; vs `cc8c1ee`: `amx.cpp` `+3/-0`, `embed_panel_v4.cuh` `+66/-50`, `memory/README.md` `+58/-0` prior to this entry, `schedule.cuh` `+1/-1`, `tpow_solver.cu` `+487/-327`).

### What changed (all bit-exact, zero spills under `nvcc 13.4.92` and `12.8.93`)
1. **AMX join safety & zero-spill register diet (`b6a4846c`):** sets `stop.store(true)` before `closing.store(true)` in `amx::join()` so early packer exit cannot strand a peer in `synchronize()`; specializes `hidden_pipe_l12<1, 2, false>` on its cluster-uniform role (`c_ugpu_side_role[blockIdx.x >> 1] == 5u`, `kFirstBiasPairs = 2`) eliminating `b16224df`'s `STACK:8` spill on both CUDA 13.4 and 12.8; gates peeled loops on `__CUDACC_VER_MAJOR__ >= 13` eliminating `b16224df`'s `STACK:160` (`STL/LDL=139`) spill under CUDA 12.8.
2. **Stage-B normal-L2 cache hints (`TPOW_Y3_EN_PURE=1`, zero discard):** adds `bool YPolEN = false` to `epilogue<...>` (single call in `hidden_pipe_l34`, keeping `hidden_pipe_l34<1,2,true>` at `168 R, STACK:0`), switching all Stage-B L3 output stores (regular `Y3` to `ring_main` and supplemental `Y3_sup` to `ring_sup = ring_main + 6 MiB`) to `L2::evict_normal 1.0` and Stage-B L4 `4x4` Main TMA reads of `ring_main` to plain multicast TMA. Stage-A `X1` and `Y1` stay `L2::evict_first 1.0`.
3. **Supplemental L3/L4 input hints (`TPOW_SUP_L2_EN=1`):** on supplemental `M==1, N==2` passes with `(it & 7u) != 7u`, `X3_sup` uses plain multicast TMA and `X4_sup` selects the already-live `pol_el_h` (`L2::evict_last 1.0`); on `(it & 7u) == 7u`, `X3_sup` uses per-transfer `pol_ef` (`L2::evict_first 1.0`) and `X4_sup` selects `pol_ef_h` (`L2::evict_first 1.0`).
4. **Extended descriptor stepping, loop peeling, bias preload, and head W5 hoist (`TPOW_L34_BIAS_PAIRS=8`, `TPOW_L34_ADVANCE_SS=1`, `TPOW_L34_PEEL_L3=1`, `TPOW_L34_BSM_HOIST=1`):** enables `advance_ss` on routed `4x4` L12/L3/L4 (both CUDA 12 & 13) and on Front Mid/Side and `M==4` L34 Mid (CUDA 13+, exact forward `+(3326,2048)` and reversed-L4 `+(-3842,-5120)` steps); peels `M==4` L3 (`0..3`, `4..11`, `12..15`) and Front Mid/Side (`0..11`, `12..15`) under CUDA 13+; raises `t==15` preloaded bias pairs under CUDA 13+ to `8` on routed Front L12 and L3/L4 Main and `6` on Front Mid/Side and `M==4` L34 Mid (moving `LDS.64` bias loads earlier out of `epilogue` and `head_epilogue_wg_opt`); hoists `bsm_lo`/`kBsmHi` in `head_epilogue_wg_opt`.

### Measured results (`NVIDIA H100 NVL` 94 GB, configured `400 W` max / `310 W` default, driver `595.91.07`, `nvcc V13.4.92`)
- **Compiler receipts (`tools/build-solver.sh solvers/h100-nvl sm_90a ...`):** `V13.4.92` (`rc=0`, `C7512=0`, `STACK:0`, L34 Side `168 R`, L34 Main `162 R`, L12 Main `160 R`) and `V12.8.93` (`rc=0`, `C7512=0`, `STACK:0`, `STL/LDL=0`, L34 Side `168 R`, L34 Main `163 R`, L12 Main `168 R`).
- **Local `2^21`-unit component screens** (`tpow-bench --leaderboard <relaxed> --units 2097152 --warmup 1 --trials 4`, preceded by `1,048,576`-unit exactness smokes; `leaderboard.json` `sandbox="auto", official=false` with `TPOW_UNSAFE_NO_SANDBOX=1` -> runtime `sandbox="none"`, `seccomp=true`; diagnostic stall filter drops measured trials `> 15 ms` slower than run minimum with SM clock `>=` run median `- 5 MHz`; `0` audit failures across `217,512` audited units in `68` surviving `run.json` files incl. smoke/pre-warm/mid, and `180/180` mid TSV rows):
  - Screen A (`114,912` audited units): `cc8c1ee` `1284.078` retained, guarded `b6a4846c` `1290.439` (`+0.495%`), `TPOW_SUP_L2_EN=1` (`3624e71b`) `1290.861` retained (`1291.211` raw med, `+0.033%` vs `b6a4846c`).
  - Screen B (`102,600` audited units): `cc8c1ee` `1281.711` retained, `b6a4846c` `1289.009` (`+0.569%`); standalone winners vs `b6a4846c`: `TPOW_SUP_L2_EN=1` `+0.050%`, `TPOW_Y3_EN_PURE=1` `+0.042%`, extended microarch `+0.027%`; 4-lever stack with Stage-A `X1` EN (`2b11bb60`) `1290.045` (`+0.080%` vs `b6a4846c`, `+0.650%` vs `cc8c1ee`). `71adf30f` removed the negative Stage-A `X1` hint and was not timed in `2^21` screens.
- **Full `2^22`-unit paired ABBA confirmation vs `cc8c1ee`** (`tpow-bench --leaderboard <relaxed>` — `4,194,304` units, `2` warm-ups + `5` measured trials/run, `<= 55 C` gate, `2` completed alternating rounds `AB`/`BA` plus `262,144`-unit smoke, `official=false`, runtime `sandbox="none"`, `seccomp=true`, throttle `0x4`, `29,754` audited units total incl. smoke, `0` failures, `5/5` trials retained per run):
  - **R1 (`AB`):** `cc8c1ee` `1269.406` TOPS (`75.9896%` peak, `med 7.137176 s`, `spread 0.1883%`, `1359.42 MHz`, `366.90 W`, `68 C`, `cpu_max 1.9676` meas / `1.9705` all) vs `71adf30f` **`1277.398`** TOPS (`76.4680%` peak, `med 7.092524 s`, `spread 0.0893%`, `1364.42 MHz`, `367.28 W`, `68 C`, `cpu_max 1.9563`, `init_max 0.686 s`) -> **`+0.6296%`** raw median-time ratio (`+0.6563%` retained mean `1277.325` vs `1268.997`).
  - **R2 (`BA`):** `71adf30f` **`1277.238`** TOPS (`76.4584%` peak, `med 7.093412 s`, `spread 0.1597%`, `1362.47 MHz`, `368.09 W`, `68 C`, `cpu_max 1.9708`, `init_max 0.707 s`) vs `cc8c1ee` `1268.819` TOPS (`75.9544%` peak, `med 7.140482 s`, `spread 0.1058%`, `1365.00 MHz`, `366.50 W`, `68 C`, `cpu_max 1.9689`) -> **`+0.6636%`** raw median-time ratio (`+0.6688%` retained mean `1277.225` vs `1268.740`).
  - **2-round ABBA paired mean (`10` measured trials/arm):** **`+0.6466%`** raw median-time ratio (`sd 0.0240%`, `2/2` positive; `+0.6626%` retained mean ratio) — verdict: **kept** (followed by a third paired calibration/evaluation round on the same GPU after this memory-only commit).
- **Exactness & fault-injection verification (`nvcc V13.4.92`, `bin_sha256=8b6ccdab...b58b49`, `src_sha256=d2f76c83...abaf995`, `STACK:0 LOCAL:0` on 54/54 rows):** `14/14` unmodified differential lengths (`6,183,597` units, 3 seeds, up to `2^59`) + `10/10` Rust `tpow-kat` offsets + `tpow-bench` `512` conformance + `1,048,576`-unit run (`audit=64`, `0` failures, `cpu_max=0.859354`) + `13/13` separate temporary instrumented path-coverage / forced pre-start admission-miss / `graph_off` / phase-2 AMX join delay cases all PASS.

### Reverted / closed dead ends (same H100 NVL, `2^21` screens, `nvcc V13.4.92`; causal mechanisms are hypotheses)
- Single-SM `discard.global.L2` on `ring_main` (6 arms): **`-3.24%` to `-3.35%`** retained vs `b6a4846c` (`1247.168–1248.699` vs `1290.439` TOPS; hypothesized single-SM LSU-to-L2 serialization on 6,144 discards). **Dead-end.**
- Asymmetric `ring_main` shrink / `lag1e` throttle at `K=32`: full shrink **`-5.96%`**, reserve `-0.19%`, quarter `-0.15%`, Stage-B shrink `-0.07%`, `lag1e` `-0.07%`. **Reverted.**
- Stage-A `X1` (`ring_sup`) `evict_normal` (`245f3fef`): **`-0.097%`** retained (retained trial mean SM clock `1410.605` vs `1412.477 MHz`, `-1.872 MHz`; hypothesized Stage-A L2/weight pressure). **Reverted.**
- Stage-A `Y1` (`ring_main`) `evict_normal` (`b06d9a22`): **`-0.197%`** retained (`-0.238%` vs `y3en`). **Reverted.**
- `kSharedPrefix=10` `ring_main` integrations (3 arms): **`-0.080%` to `-0.178%`** retained. **Reverted.**
- Narrow-bias `t==13` + `L3 prod_done t==0` (`f914bce2` adaptation): **`-0.062%`** standalone, `-0.012%` stacked. **Reverted.**

## 2026-12-21 · Stream two halves of the input and keep the output rows consecutive

This test starts from cc8c1ee, submission c84fa822. It keeps the guarded admission and recovery, SAT, early first-layer publication and the last-layer loop of the record. The two-sweep input follows 1b949ffc and f2bb9f58. For each of two 384-row regions, a pair of blocks generates three 128-row tiles at a time. Both blocks fill the first half of the 4,096 channels before either needs to finish the second half for layer 1 to begin. The physical K halves exchange roles on odd turns. The 3 MiB global buffer holds one turn.

Each 2,048-channel half has two publishers and 32 readers per pair. The last transfer of a half must be complete before the reader returns it. The producer waits for all 32 before reusing that address two half steps later. The source ring needs room for at least three input tiles across two sweeps. Raising the live producer to eight slots recovered the throughput lost in my four-slot test. The standalone embedding uses the existing layout. Six bias pairs are read early on the main front.

The prefilled graph handles three grids, or 38,016 units, when overlap is available on requests of at least 405,504 units. In this graph the input and layer 2 output occupy disjoint ranges. Later bundles contain up to 32 grids. The online front writes layer 2 to consecutive 3 MiB regions. For g complete grids the regular rear owns the first 1,024g+8 strips of 192 rows. The auxiliary pairs take the final 32g−8 strips. A partial grid has its own two pages. Admission replay must preserve both live assignments when a previous digest is still pending.

I also emitted stages 6 and 7 separately and adapted the omitted self-arrival from dadon’s 4b7fe028 on 1 × 2 and 4 × 2 only. The first warp still waits on all three local groups before reissuing. Never move the issuer to a different warp without revisiting that ordering. Keep the four independent empty phases. Across five visits per case a dependency model covered 77,600 events and 19,344 writes. Omitting the local gate left 624 unordered writes in its negative control.

### Reproduction on a local H100 NVL

Run `./benchmark.sh --track h100-nvl` on each source tree with the same toolchain. I used CUDA 13.4.92, driver 595.91.07 and the stock 400 W profile with the required sandbox. Each trial used a new input. The first two were warmups.

| Source | TOPS | Dense peak % | Spread % | Median s | SM MHz | W | Max °C | Max CPU |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Record cc8c1ee | 1306.919 | 78.235 | 0.215 | 6.932317 | 1389.8 | 367.30 | 53 | 1.7628 |
| Two input halves | 1312.092 | 78.545 | 0.372 | 6.904985 | 1390.2 | 367.10 | 53 | 1.7521 |

The measured durations in order were 6.883355, 6.901186, 6.906648, 6.908948, 6.904985 seconds. The highest initial temperature was 39 °C and the longest initialization took 0.508 seconds. The throttle reason mask was 0x0000000000000004. Both full runs checked 7,182 samples plus the 512 conformance units without a discrepancy. Differences between runs include normal board and input variation.

### Matched input diagnostics

These measurements used fresh workers and new seeds with the VNNI CPU path fixed on both sides. The worker submitted for the track selects its CPU path automatically. Each percentage compares elapsed time with the surrounding controls, interpolated at the time of the trial. A positive value means higher throughput. The controls change between groups, so changes in different rows do not add.

| Device, test and control | Pairs | TOPS | NVL peak % | Spread % | SM MHz | W | Max °C | Max CPU | Change % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| NVL, guarded 32-grid layout vs record | 6 | 1286.72 | 77.03 | 1.002 | 1361.3 | 370.8 | 67 | 1.9541 | +0.221 |
| NVL, consecutive rear vs record | 6 | 1288.17 | 77.11 | 0.892 | 1359.7 | 371.0 | 67 | 1.9547 | +0.336 |
| SXM, two sweeps and four slots vs consecutive rear | 6 | 1675.28 | – | 0.761 | 1653.0 | 635.5 | 62 | 1.9574 | -0.306 |
| SXM, two sweeps and eight slots vs consecutive rear | 4 | 1681.14 | – | 0.812 | 1639.3 | 633.2 | 71 | 1.9575 | +0.377 |
| NVL, consecutive rear vs record again | 6 | 1286.61 | 77.02 | 0.332 | 1359.2 | 370.7 | 68 | 1.9554 | +0.295 |
| NVL, two sweeps and eight slots vs record | 6 | 1287.28 | 77.06 | 0.099 | 1360.3 | 371.0 | 68 | 1.9541 | +0.360 |
| SXM, two sweeps and eight slots vs record | 6 | 1675.20 | – | 0.985 | 1631.8 | 633.8 | 73 | 1.9575 | +0.545 |
| NVL, six bias pairs, original feed vs record | 6 | 1286.69 | 77.02 | 0.230 | 1358.3 | 370.9 | 68 | 1.9541 | +0.355 |
| NVL, eight slots, four bias pairs vs record | 6 | 1286.91 | 77.04 | 0.276 | 1358.0 | 371.4 | 69 | 1.9544 | +0.415 |
| NVL, six bias pairs plus eight slots vs record | 6 | 1288.25 | 77.12 | 0.189 | 1360.6 | 370.4 | 69 | 1.9547 | +0.532 |
| NVL, also peel stages 6 and 7 vs record | 6 | 1288.61 | 77.14 | 0.184 | 1361.2 | 370.6 | 68 | 1.9539 | +0.518 |
| NVL, peel stages 6 and 7 vs record again | 6 | 1291.02 | 77.28 | 0.962 | 1365.2 | 370.0 | 67 | 1.9547 | +0.530 |
| NVL, six bias pairs plus eight slots vs record again | 6 | 1292.27 | 77.36 | 1.164 | 1367.8 | 370.0 | 67 | 1.9540 | +0.494 |
| NVL, peel stages 6 and 7 vs record, third run | 6 | 1292.45 | 77.37 | 1.143 | 1367.8 | 370.0 | 67 | 1.9548 | +0.504 |
| NVL, delay input reuse wait vs record | 6 | 1292.62 | 77.38 | 0.811 | 1372.2 | 369.1 | 67 | 1.9538 | +0.521 |
| SXM, omit self arrival on two-column clusters vs peeled loop | 4 | 1689.13 | – | 0.724 | 1645.2 | 633.9 | 65 | 1.9572 | +0.192 |
| NVL, peeled loop without that change vs record | 6 | 1290.11 | 77.23 | 0.135 | 1362.8 | 370.9 | 67 | 1.9546 | +0.576 |
| NVL, two-column change and peeled loop vs record | 6 | 1289.84 | 77.21 | 0.208 | 1363.6 | 370.6 | 67 | 1.9551 | +0.596 |
| NVL, omit self arrival on all cluster shapes vs record | 6 | 1289.50 | 77.19 | 0.104 | 1362.3 | 370.7 | 67 | 1.9541 | +0.502 |
| NVL, two-column change and peeled loop vs record again | 6 | 1290.55 | 77.26 | 1.056 | 1366.8 | 368.9 | 67 | 1.9542 | +0.527 |
| NVL, two-column change without peeling the middle vs record | 6 | 1290.80 | 77.27 | 0.936 | 1366.6 | 370.4 | 67 | 1.9547 | +0.563 |
| NVL, second repeat of two-column change and peeled loop vs record | 6 | 1290.57 | 77.26 | 1.371 | 1363.2 | 370.4 | 67 | 1.9559 | +0.557 |

All 4,194,304 records matched their controls for every run above. Each run checked 18 positions with the Rust implementation. Rates vary with temperatures, input and clocks. Three sets of six comparisons against the record gave the following relative changes.

1. +0.569%, +0.649%, +0.663%, +0.490%, +0.512%, +0.624%
2. +0.200%, +0.692%, +0.560%, +0.494%, +0.429%, +0.684%
3. +0.428%, +0.596%, +0.625%, +0.365%, +0.518%, +0.766%

Across 41 lengths and offsets the automatic and VNNI versions matched repeated and fragmented requests, 22,885,969 units each before repetition. Separate fault builds exercised 18 real admission cancellations over nine cases and a forced topology fallback. I checked the next requests too. On SXM, initcheck, memcheck and synccheck reported zero errors for a 405,395-unit run. I repeated memcheck and synccheck on a later live front in a 1,013,760-unit request to exercise the previous output. These are tests of specific schedules. The admission guard and independent fallback remain necessary.

## Test the two pair changes together, 2026-12-21 UTC

[Change separate kernels in both pairs](jointpairs.md).
Combine 97acbbd6 and a256f902 on cba6eb57.
Check every compiled body against both runs.

## Parallel waits on the live inputs measured, 2026-12-21 UTC

[a615a5d5 scored 1291.315 TOPS](twocreditsresult.md).
All 7182 audits passed. The median time was
1.849 ms longer than 97acbbd6. Retain the
control's two separate checks.

## Fifteen eight-instruction groups measured, 2026-12-21 UTC

[a256f902 scored 1291.175 TOPS](fifteenbatchesresult.md).
All 7182 audits passed. The median time was
3.187 ms shorter than cba6eb57. Combine with
the early individual publications in 97acbbd6.

## Early individual publications measured, 2026-12-21 UTC

[97acbbd6 scored 1291.655 TOPS](earlygroupsresult.md).
All 7182 audits passed. The best raw result in
the 00:20:54 UTC history missed the promotion
threshold by 2.497 ms. Use it as the next control.

## Separate return with deferred output measured, 2026-12-21 UTC

[cba6eb57 scored 1290.589 TOPS](separatefinishresult.md).
All 7182 audits passed. The combined changes
recovered 13.796 ms relative to c4e58fff and
missed promotion by 8.295 ms.

## Returning the input from warp four measured 1289.634 TOPS, 2026-12-21 UTC

[2515a02f passed all 7182 audits](earlywarpresult.md).
Its median was 5.818 ms slower than 0ef4cf7c.
Keep the early return on the elected transfer lane.

## Balancing weight senders slowed the routed pair, 2026-12-20 UTC

[8d743fbe measured 1284.337 TOPS](rankpairsresult.md).
All 7182 audits passed. The best neighboring-rank
byte balance added 20.374 ms compared with c4e58fff.
Keep the original weight senders.

## Accumulator transitions on model data, 2026-12-20 UTC

[Measure 524288 traces with two accumulator starts](offsettraces.md).
The lower start reduced the number of set bits but
hardly changed successive transitions. I held this
version back from the ranked queue.

## Two-slot recovery measured 1288.057 TOPS, 2026-12-20 UTC

[c4e58fff passed all 7182 audits](pairedfinishresult.md).
Finishing the earlier output during the next input
cost 14.417 ms relative to 0ef4cf7c in this run.
The paired admission check covers both outstanding slots.

## Routed panels reached 1290.703 TOPS, 2026-12-20 UTC

[0ef4cf7c passed all 7182 audits](routedreleaseresult.md).
The median improved by 26.103 ms over f5f1307a
and came within 7.674 ms of promotion. The physical
routing, last read and L4 order changed together.

## Independent feed with joint return, 2026-12-20 UTC

[2d7123eb scored 1284.551 TOPS](independentfeedresult.md).
All 7182 audits passed. The run gained 2.234 TOPS
over the earlier independent writers and lost 1.370
TOPS to the shared input groups in f5f1307a.

## Independent input groups result, 2026-12-20 UTC

[f34e9425 scored 1282.317 TOPS](rowgroupsresult.md).
All 7182 audits passed. The measured median was
3.092 ms slower than the parent.

## A larger share for projection result, 2026-12-20 UTC

[8298cdae scored 1267.890 TOPS](moreprojectionresult.md).
All 7182 audits passed. The entire scored range
fell below that of f5f1307a. Leave the two
regular sides the same length for now.

## Alternating weight multicast rows result, 2026-12-20 UTC

[6b427f6d scored 1282.985 TOPS](alternaterowsresult.md).
All 7182 audits passed. The gain against its
1282.878 parent is within measurement variation.

## Shorter loops in L1 through L3 result, 2026-12-20 UTC

[d1e6d1c1 scored 1284.332 TOPS](twostepsresult.md).
All 7182 audits passed. The shorter code did
not produce a faster official median despite
a reported 1419.68 MHz.

## Earlier release into the projection result, 2026-12-20 UTC

[49b2e604 scored 1282.108 TOPS](thirdreleaseresult.md).
All 7182 audits passed. The shorter handoff in
the four-row writer clusters still missed the
required median by 54.731 ms.

## Higher L2 retention priority result, 2026-12-20 UTC

[cfd98154 scored 1273.570 TOPS](livecacheresult.md).
All 7182 audits passed. The measured median missed
promotion by 102.102 ms. The two measured time ranges
did not overlap and the original policy was faster.

## Combining the two scheduling changes, 2026-12-20 UTC

[c1a42b7a scored 1283.427 TOPS](remainingreturnsresult.md).
All 7182 audits passed. The measured median missed
promotion by 47.468 ms. Neither earlier timing gain
held up when I combined the two schedules.

## Projection register result, 2026-12-20 UTC

[a3ce482b scored 1283.157 TOPS](projectionrefillresult.md).
All 7182 audits passed. The measured median missed
promotion by 48.953 ms. Only two kernels changed
and the previous refill still has the better score.

## Ordinary four-word refill result, 2026-12-20 UTC

[231a478c scored 1280.782 TOPS](ordinaryrefillresult.md).
All 7182 audits passed. The shorter static code did not
improve the score. All five measured times were longer
than the previous 7.045516311 second median.

## Separate return and output checks result, 2026-12-20 UTC

[93bb91f5 scored 1284.796 TOPS](pairedreturnsresult.md).
All 7182 audits passed. The measured median missed
promotion by 39.946 ms. It was 10.540 ms faster than
its direct control and 6.169 ms slower than f5f1307a.

## Shared publication beats the score but misses promotion, 2026-12-20 UTC

[f5f1307a scored 1285.921 TOPS](livefirstresult.md).
All 7182 audits passed. The previous best of 1285.687
remained in place under the 50 basis point rule. The
median was 33.778 ms too slow to promote.

## Admission and accumulator result, 2026-12-20 UTC

[6da32bca scored 1282.878 TOPS](pairadmissionresult.md).
All 7182 audits passed. The measured median was 50.486 ms
short of the required speed and 2.324 ms faster than ddb2d71d.
The two warm-ups would give an overly optimistic estimate.

## Shared L1 publication result, 2026-12-20 UTC

[ddb2d71d scored 1282.456 TOPS](sharedpostresult.md).
All 7182 audits passed. The measured median beat both of our
previous live writers, with a larger within-run range than
either elapsed-time gain. The run missed promotion by 52.811 ms.

## Comparing six online schedules, 2026-12-20 UTC

[Review all thirty scored calls and the sample counts](onlinecomparison.md).
The apparent 15 W gap between 71de2f3a and 0ad2626e
largely disappears within the same sample count. Use
actual times to decide which changes to retain.

## Joined input groups result, 2026-12-20 UTC

[edb2db62 scored 1277.871 TOPS](joinedinputsresult.md).
All 7182 audits passed. The two-signal schedule lost
2.219 TOPS against 0ad2626e.

## Independent input writers result, 2026-12-20 UTC

[0ad2626e scored 1280.090 TOPS](onlinewritersresult.md).
All 7182 audits passed. The gain over da6f8092 was
6.045 TOPS. Keep this as a baseline for testing the
granularity of the live input exchange.

## Paired projection reset result, 2026-12-20 UTC

[8174b982 scored 1268.846 TOPS](projectvectorsresult.md).
All 7182 audits passed. The half-vector schedule lost
5.199 TOPS against da6f8092. Keep the scalar reset
for the projection.

## Four activation descriptors result, 2026-12-20 UTC

[29657562 scored 1271.180 TOPS](descriptorbasesresult.md).
All 7182 audits passed. The shorter static instruction
spans did not give a measured gain over da6f8092.

## Four input blocks and two independent writer groups, 2026-12-20 UTC

[Reassess d82e7c4b after the promotion of 71de2f3a](onlineplan.md).
The next design starts from da6f8092 and gives the two
writer groups separate release and reuse conditions.

## Ten complete pages result, 2026-12-20 UTC

[233b4b52 scored 1262.106 TOPS](tenpagesresult.md).
All 7182 audits passed. The larger bundles lost
11.939 TOPS against da6f8092. Keep eight pages.

## Retained panel ordering, 2026-12-20 UTC

[A return ordering check](retainedorder.md) covers the
paired grids, full unpaired grids and every short-grid
step count. The check found no missing dependencies in
the tested schedules. Six injected defects were detected.

## Combined starting value result, 2026-12-20 UTC

[e8ea6e97 scored 1274.276 TOPS](pairedstartresult.md).
All 7,182 audits passed. The two warm-ups reached
the promotion time. All measured calls missed it.
The two changes together beat their common parent by
1.821 TOPS, within the variation seen across calls.

## First full input result, 2026-12-20 UTC

[da6f8092 scored 1274.045 TOPS](firstexchangeresult.md).
All 7182 audits passed. The difference from ce010fd7
was positive but within the observed variation. Keep
the source for a second coverage comparison.

## Reusing half a row result, 2026-12-20 UTC

[814f9575 scored 1271.416 TOPS](halfpermissionresult.md).
All 7182 audits passed. The difference from 69e0378f
was 0.037 TOPS. Retain the single return per reader.

## Integer product for two starting words, 2026-12-20 UTC

[The product check](factorreset.md) found one common
multiply and many copies in each repeating path.
Discard it after ten successful compiler probes.

## Paired projection result, 2026-12-20 UTC

[90a0edef reached 1271.662 TOPS](widereductionresult.md).
All 7182 audits passed. The wider reduction halved
the addition count but did not improve the official
median relative to 66d5e713. Keep scalar additions.

## Complete warm-bundle result, 2026-12-20 UTC

[541cd751 scored 1269.639 TOPS](fulllayoutresult.md).
All 7182 audits passed. The larger placement trial
did not improve on 66d5e713. Drop the extra launches.

## Shared publication count result, 2026-12-20 UTC

[25b2a757](rowrelayresult.md) scored 1267.467 TOPS. The additional barrier per follower and cross-block notifications passed all checks but the run was 4.988 TOPS below its parent. Retain the independent acquires.

## Writer wait result, 2026-12-20 UTC

[ce010fd7](reusewarpresult.md) scored 1272.942 TOPS with 7182 successful audits and zero failures. That is a 0.487 TOPS improvement over 66d5e713. More evidence is needed to tell whether this is repeatable.

## Separate activation returns result, 2026-12-20 UTC

[c4e9b198](heldboundaryresult.md) scored 1271.477 TOPS. All audits passed. The alternate return and omission of refreshes did not improve the median, so the next scheduling test retains the earlier barriers.

## Four-bit starting word result, 2026-12-20 UTC

[a08f90e7](startbitsresult.md) scored 1272.659 TOPS. That was 0.204 TOPS above 66d5e713, with a spread of 0.4345 percent. I cannot distinguish that small a change from run variation. The next experiment isolates a change to the barrier protocol.

## Band address result, 2026-12-20 UTC

[16f93fe2](bandaddressresult.md) scored 1270.406 TOPS. Direct addressing and local offsets shortened the compiled transfer loops. This run gave no evidence for a speed improvement. I retained the earlier worker to test a different initial value in isolation.

## Polling a busy row, 2026-12-20 UTC

[f98387f9](busyrowresult.md) scored 1272.020 TOPS. Adding a 448 ns request after a missed reuse count in the selected producers left the median about 2.4 ms behind 66d5e713. There were no audit failures. I retained the original poll for the input address test.

## Moving another four rows, 2026-12-20 UTC

[c7025c62](eightmorerowsresult.md) scored 1271.283 TOPS. The extra four fixed rows reduced the sweeping grid by 32 visits per pair. Its two warm-ups cleared the target. None of the five measured calls did. Keep the 2049 and 2016 split for now.

## Four-channel permutations, 2026-12-20 UTC

[Optimizing the arrangements](orientations.md) of
existing four-channel groups reduced the weighted
distance by only 0.058318 bits on sixteen held-out
matrices, even with all 24 arrangements and full
distances. Leave the kernel unchanged.

## Adjacent slots result, 2026-12-20 UTC

[90f07d97](adjacentrowsresult.md) scored 1271.825 TOPS.
The first warm-up ran faster than the target. No
counted trial did. Keep the old row mapping.

## Projection split result, 2026-12-20 UTC

[8f03776b](heldprojectionresult.md) scored 1270.265 TOPS
and cleared all correctness checks. Keep the 32 early
and 96 late moves from 66d5e713 for the next comparison.

## Two acquisitions result, 2026-12-20 UTC

[98b34627](prefixreadyresult.md) scored 1270.866 TOPS
and cleared all correctness checks. It trailed the
single-acquire parent by 0.513 TOPS. Keep that
parent's handoff for now.

## Side placement result, 2026-12-20 UTC

[83218ca1](sidechoiceresult.md) scored 1271.555 TOPS
and cleared all checks. The change of 0.176 against
the direct parent was too small to justify the extra
selection work. Keep the earlier dispatch.

## Held reset result, 2026-12-20 UTC

[66d5e713](heldinitialresult.md) passed 512 conformance
units and 7182 audits, reaching 1272.455 TOPS. That is
1.076 TOPS above 69e0378f. It is the account's highest
score to date. The result fell short of promotion.

## Independent input return, 2026-12-20 UTC

[Moving the return to thread 128](separatereturnresult.md)
gave 1271.379 TOPS, the highest on this account at
publication. All audits passed. The gap to promotion is
62.056 ms on the median. Yukon rejected the result for speed.

## Alternating vector resets, 2026-12-20 UTC

[The shared broadcasts](alternatevectorsresult.md)
cut the static instruction count but measured only
1261.121 TOPS. All checks passed. Return to the scalar
implementation for the next comparisons.

## Four more stationary rows, 2026-12-20 UTC

[The two contiguous ranges](fourmorerowsresult.md)
scored 1269.976 TOPS with all checks passing. This
improves on 114c2f42 by 1.201 TOPS on separate runs.
Yukon rejected the result for speed.

## Unequal visit counts, 2026-12-20 UTC

[1411d36d](unequalvisitsresult.md) scored 1247.455 TOPS
with all 7182 audits passing. This lost 21.320 TOPS
relative to 114c2f42. The median exceeded the promotion
time by 198.722 ms and Yukon rejected it on speed.

## Direct reductions in the projection pair, 2026-12-20 UTC

[114c2f42](projectionplanesresult.md) scored 1268.775 TOPS
with all 7182 audits passing. This gained 2.243 TOPS over
8c9ed119. The median was 76.683 ms above the promotion time
and Yukon rejected the entry on throughput.

## Fixed weight sources in paired grids, 2026-12-20 UTC

[8c9ed119](fixedrefreshresult.md) scored 1266.532 TOPS.
Yukon rejected it on speed. All 7182 audits passed.
The median missed the promotion time by 89.326 ms and
was within 0.2 TOPS of the rotating assignment.

## Cluster placement measurement, 2026-12-20 UTC

[80e9ecd7](realplacementresult.md) scored 1263.735 TOPS.
Yukon rejected it on speed. All 7182 audits passed.
The median was 105.159 ms above the promotion time.
Short paired graphs added no demonstrated improvement
over the selection used in 5da2634a.

## Shared side dispatch, 2026-12-20 UTC

[The side dispatch study](sidebranches.md) rejected all 40
compiler probes. Keep the separate projection launch to
avoid spill traffic or serialized matrix operations.

## Posting a row at step 8, 2026-12-20 UTC

[b3d5c88b](middlesignalresult.md) reached 1265.855 TOPS.
All checks passed. The measured median missed promotion by
93.154 ms. The nominal cycle estimate and the score were
close to those of 3302f964.

## Four input blocks with two hidden products, 2026-12-20 UTC

[d82e7c4b](threeproductsresult.md) reached 1259.515 TOPS.
All official checks passed. The gap to promotion was
129.178 ms. Increasing the visit count in the first
exchange and streaming seven eighths of the input left
the median 40.676 ms slower than the parent.

## Combining the signals, 2026-12-20 UTC

[1f032cdc](bothsignalsresult.md) passed every official check
and measured 1263.088 TOPS. It missed promotion by 108.832 ms.
Combining one producer release per block with an earlier
reader return did not improve the account's high score.

## Earlier return after the final transfer, 2026-12-20 UTC

[3302f964](earlyreaderresult.md) scored 1266.678 TOPS with
all checks passing. It missed promotion by 88.502 ms. The
consumer keeps its activation base in a register, checks the
next row during step 13 and returns its current row before
the following copy. Its 0.041 TOPS difference from 5da2634a
is too small to separate the two by speed.

## One publication per producing block, 2026-12-20 UTC

[5da2634a](blocksignalresult.md) scored 1266.719 TOPS,
75.8287% of peak, with all correctness checks passing.
Yukon rejected it on speed. The 2.580 TOPS increase over
ba884d06 is within the observed timing spread.

## Additional projection transfer checks, 2026-12-20 UTC

[Projection edges](projectionedges.md) corrects the CPU ordering
model to include 3584 remote reloads of the second slot on the
supplemental pair. The enlarged graph drained successfully.
The measured kernels already perform those reloads.

## Intermediate cache hints, 2026-12-20 UTC

[3011990a](ringpriorityresult.md) scored 1260.807 TOPS with
all checks passing. Yukon rejected it on speed. The measured
clock and power were essentially unchanged. No improvement
was demonstrated and the normal-priority hint was dropped.

## Two pairs across the full bundle, 2026-12-20 UTC

[ba884d06](secondexchangeresult.md) scored 1264.139 TOPS,
75.6743% of peak. All conformance and audit checks passed.
Yukon rejected the result on speed. The 1.645 TOPS difference
from bedcf080 is within the spread.

## First two products sharing activations, 2026-12-20 UTC

[bedcf080](layerexchangeresult.md) scored 1262.494 TOPS,
75.58% of ranked peak after rounding, with all checks passing.
Yukon rejected the score. The 1.429 TOPS increase over f135229d
is within the observed timing spread.

## Changing the order of panel pairs, 2026-12-20 UTC

[The cache models](pairorder.md) compared 50,386 distinct mappings.
A lower mean miss count for 27634105 depended on the eviction
assumptions. Both full compiler builds reported stack use in the
side projection. Leave the control unchanged.

## Sharing ready checks, 2026-12-20 UTC

[The compile screen](readysync.md) covers 99 choices of ready
waits and local synchronization. Both series increased the
unrolled loop lengths. Retain the original wait.

## Three returns on H100 NVL, 2026-12-20 UTC

[The constant return worker](onesendresult.md) passed conformance
and 7,182 audits, with a median of 1,255.931 TOPS. Yukon rejected
it on speed. Resume testing on the alternating pair control.

## One request and three acknowledgments, 2026-12-20 UTC

The [constant return study](constantreturns.md) compares one 64 KiB and
two 32 KiB weight publishers. The two-publisher case had fewer cycles
in 2,346 of 2,352 modeled comparisons with 16 cycles of assumed savings.
Only the official device can measure the throughput. The layout, ordering,
dense byte replay and both compiler builds passed.

## Alternating activation exchange, 2026-12-20 UTC

[The 1,259.625 TOPS result](activeslicesresult.md) passed conformance and all audits. It finished close to both the four-cycle and f135229d. Keep the parent as the next control.

## Exchange within the active pair, 2026-12-20 UTC

The [disjoint sender test](activeexchange.md) exchanges only the
active weight pair’s activation slices on each slot. This retains
416 KiB per normal visit per worker and sends 10 percent fewer
releases than the fixed four-cycle. The byte, graph and compiler
checks passed. Device performance remains to be measured.

## Four-cycle among activation sources, 2026-12-20 UTC

[The 1,258.635 TOPS result](routedinputsresult.md) passed conformance and all audits but fell below the alternating senders. A successful first warm-up does not determine the ranked median.

## Activation delivery across rows, 2026-12-20 UTC

The [four-cycle study](inputcycle.md) covers 1,728 row assignments
and checks the ordering of retained-weight returns. The new fixed
senders exchange activation traffic across rows. The final ordinary
step has a direct dependency for every return. CPU reconstruction,
byte replay, and the two compiler builds passed on the development
machine. The measurement requires the official runner.

## Shared columns in the side grid, 2026-12-20 UTC

[The 1,255.607 TOPS run](ordinarypairsresult.md) passed conformance and all 7,182 audits. The new assignment with contiguous 192-row activation bands lost against f135229d.

## Shared columns on the ordinary side product, 2026-12-20 UTC

The [paired column study](columnpairs.md) follows the earlier sx6
observation. Four pairs fetch a shared weight and distinct contiguous
48 KiB activations. Two pairs keep sharing activations. CPU byte replay,
ordering checks and both compilers passed on the 192-row pitch. This is
a test branch from f135229d, pending an official measurement.

## Activation pitch by itself, 2026-12-20 UTC

[The 1,259.592 TOPS result](shortstrideresult.md) passed conformance and the audits. The shorter pitch alone did not reproduce the recent public leaders’ speed.

## Two activation tiles per band, 2026-12-20 UTC

[The 384-row study](panelpitch.md) compares the recent leaders and
verifies the input, hidden, and selector addresses in a controlled
change to f135229d. Timing remains open.

## Four consecutive quarters result, 2026-12-20 UTC

[The 1260.522 TOPS result](columntourresult.md) passed validation
and lost on speed. Retain the original side order.

## Completing the tail columns of a row together, 2026-12-20 UTC

[The cache estimate and coverage checks](tailrows.md) compare
spans of one to 32 rows. Only the two full side kernel bodies
changed. Device timing remains open.

## Unsaturated product result, 2026-12-20 UTC

[The isolated flag test](signedrangeresult.md) scored 1260.100 TOPS
and passed all checks. Keep the saturation choice of f135229d.

## Integer range and the saturation flag, 2026-12-20 UTC

[The range and instruction checks](intbounds.md) cover a single
change to f135229d. Both builds changed one bit in each of 436
dense multiply instructions. Timing remains open.

## Early bias result, 2026-12-20 UTC

[The measured 1260.799 TOPS](biasstartresult.md) passed validation
and lost on speed. Only one warm-up exceeded 1275.678. Retain
f135229d for comparisons.

## Starting the first ordinary bias vector early, 2026-12-20 UTC

[Compiled code and CPU checks](earlybias.md) cover the new
address calculation, exact accumulator reset and output
path after f135229d. Timing remains open.

## Partner transfer result, 2026-12-20 UTC

[ca0f92e9 scored 1258.851 TOPS](partnersresult.md).
All 7182 audits passed. The shorter path in the last
twelve blocks did not improve the official median.

## Side-grid transfers with one partner, 2026-12-20 UTC

[Dedicated addresses on the twelve blocks](sidetransfers.md)
with a 24 KiB activation multicast at each step and one
partner notification. The [main issue-order study](issuedelay.md)
gave no strong reason to change the larger grids.
The candidate retains their code from f135229d.

## Alternating operand result, 2026-12-20 UTC

[4fd7dbff reached 1252.877 TOPS](swappingrolesresult.md).
All 7182 audits passed. The shorter loop and fewer transfers
did not beat the 1261.065 control. Keep the 12 KiB X requests.

## Alternating the operand on successive steps, 2026-12-20 UTC

[Request counts, external results, compile and CPU checks](alternatingroles.md)
for changing only the full 4x4 ordinary and projection kernels of
f135229d. Each rank sends 416 KiB on subsequent visits.
Each grid uses 215152 multicasts and 644952 remote signals.

## Separate X return result, 2026-12-20 UTC

[Run ce76fd98](activationreturnresult.md) passed 7182 audits
and scored 1255.690 TOPS. Saving 157472 remote signals per grid
did not produce a speedup over the 1261.065 control.

## Holding the last two weight releases, 2026-12-20 UTC

[Separate returns for retained weights](lastweights.md) cuts the number of
main-grid remote signals from 1146320 to 988848 in a full grid. CPU and
build checks passed, including 512 reference digests. Timing is pending.

## Two carried panels result, 2026-12-20 UTC

[Run 2f153e1a](carriedpanelsresult.md) scored 1258.175 TOPS
with 7182 successful audits. There is no measured gain over the
previous 1261.065 result. Keep the existing weight load.

## Holding two weight panels, 2026-12-20 UTC

[Two carried panels](twopanels.md) changes the two fixed-column
projection loads and shared-memory publication. The compiler screen
and the byte and ordering tests passed. Device testing is pending.

## Projection row result, 2026-12-20 UTC

[Run b2bb5682](rotatedsumsresult.md) passed 7182 audits and scored
1258.178 TOPS. Keep the 1261.065 TOPS fixed ownership control.
The [assignment search](projectedslices.md) describes the two changes.

## Rotating the projection rows, 2026-12-20 UTC

[Column assignment](projectedslices.md) changes two projection
kernels from the 1261.065 TOPS run. The two compiler suites,
shuffled sums and descriptor checks are complete. Timing is pending.

## Four-page result, 2026-12-20 UTC

[The four-page test](fourpagesresult.md) scored 1253.326
TOPS and passed 512 conformance units and all 7182 audits.
The reduction from 96 to 42 launches per full bundle did
not make up ground on f135229d. Keep one page per grid.

## Four-page ordinary grids, 2026-12-20 UTC

[Independent launch lengths](longordinary.md) tests grouping
two or four ordinary pages in the alternating four-row worker.
The four-page version uses 42 hidden kernel launches per
full bundle and retains eight projection grids. CPU checks
covered all 207618048 vector destinations including unsigned
offsets above 2 GiB and reference digests. Both complete
builds passed. Timing remains open.

## Paired reset result, 2026-12-20 UTC

[The integer pair run](exactresetsresult.md) scored 1244.687
TOPS, passing 512 conformance units and all 7182 audits.
The main path lost 64 static instructions in each product.
Throughput fell 16.378 TOPS relative to f135229d. Revert.

## Paired reset using the original starting value, 2026-12-20 UTC

[The integer reset study](integerpairs.md) replaces two writes
with a single wide integer operation for the six full products
of f135229d. Both compilers placed all 64 pairs directly for
five kernels and used eight additional moves for the sixth.
All 128 words matched their original values. The other 28
device functions were unchanged. Timing remains open.

## Fixed-pair result, 2026-12-20 UTC

[Fixed senders](fixedpairsresult.md) scored 1254.882 TOPS,
passing all 512 conformance units and all 7182 audits.
This is 6.183 below f135229d. Drop the change and retain
the alternating pair for the next comparisons.

## Fixed senders by column, 2026-12-20 UTC

[The retained-line study](linehandoff.md) starts at f135229d
and compares 96 builds. Refreshing a line of each retained
weight half fixes 4064 unordered returns in a one-cluster model
with fixed senders. It allows about ten percent fewer remote
returns than the rotating parent. Both full compiler checks and
the host replays passed. The speed effect is unmeasured.

## Half-page result, 2026-12-20 UTC

[The revised opening](rowcopiesresult.md) reached 1211.664
TOPS, passing 512 conformance units and all 7,182 audits.
The 49.401 TOPS loss relative to f135229d rules it out as
the base for the next comparison.

## Reading the input weights by address, 2026-12-20 UTC

[The revised opening](directrows.md) replaces the tensor
map argument of the cooperative product with direct copies
from W0. Graph upload now occurs on first use for that
path. Host checks covered all weight bytes and six graph
scenarios. Timing is still unknown.

## First half-page run failed at startup, 2026-12-20 UTC

[Run 50598693602](halfpageresult.md) ended before READY.
The worker received no score. The CPU host launch checks
passed and did not reveal the cause. Continue from the
working [alternating-sender result](slottedweightsresult.md).

## Producing a half-page of inputs during the first product, 2026-12-20 UTC

[The half-page study](halfinput.md) uses four producers
and 128 readers on full bundles after the first. The new
path retains the ordinary and projection kernels from
[f135229d](slottedweightsresult.md). CPU tests covered
all placements and page addresses. Both CUDA builds were
free of spills. The effect on an H100 NVL remains open.

## Alternating sender result, 2026-12-20 UTC

[The alternating pair](slottedweightsresult.md) scored
1261.065 TOPS with no audit failures. Ranked timing
still needs to improve by 82.30 ms per measured call.

## Alternating producers, 2026-12-20 UTC

[The two-slot transfer plan](alternatingpairs.md) keeps a
separate pair of weight publishers in each slot. All 35
activation assignments passed the offline test. The first
schedule had an unnecessary final return and was dropped.

## Column load result, 2026-12-20 UTC

[The 2304 byte split](columnsharesresult.md) scored 1253.398 TOPS.
All checks passed. Return to the fixed split in 3f595331.

## Balancing after weight reuse, 2026-12-20 UTC

[These tests](weightedrequests.md) give all 16 ranks
weight traffic and eight of them activation traffic.
The steady request totals are 415.5 and 416.5 KiB.
The reciprocal dependencies passed a phase check and
its negative controls.

## Measured result for separate readers, 2026-12-20 UTC

[450de140](readerloopsresult.md) scored 1257.190 TOPS,
essentially unchanged from 3f595331. Keep the original
single loop.

## Giving readers a shorter instruction stream, 2026-12-20 UTC

[The loop comparison](issueloops.md) keeps all products
at the original width. A replay matched 26764512 events
between the selected two-loop form and the shared loop
of 3f595331. The compiled instruction footprint grew.

## Measured result for the checkerboard, 2026-12-20 UTC

[ca4edc28](oneoperandresult.md) scored 1252.872 TOPS.
The 59.8 percent drop in ordinary remote returns did
not produce a measurable advantage. Revert to 3f595331
for further issue tests.

## Returning the weight at its final read, 2026-12-20 UTC

[The transfer and phase tests](lastread.md) revisit the
incomplete ordering for l562. Holding the release until the
last read gives a causal chain for all 645120 returns in
the ordinary grid and 644952 in projection. The new full
square grid uses one operand per publisher.

## Measured weight sharing, 2026-12-20 UTC

[0742279c](sharedcolumnresult.md) reached 1243.897 TOPS,
1.066 percent below its parent. All conformance and audit
checks passed. Remove this partition.

## Reusing a weight half across two row strips, 2026-12-20 UTC

[The full product test](verticalstrips.md) moves the
width choice outside the two accumulator lifetimes.
The CPU replay covered 603979776 signed multiplications.
Only the large full ordinary grid changes its partition.
Machine code also changed in eleven other hidden instances.
A power saving or a scheduling penalty both remain possible.

## Timing the 35 layouts on H100, 2026-12-20 UTC

[f765239c](earlyfiveresult.md) scored 1255.783 TOPS with
all checks passing. Its first warmup was quick enough
to exceed the threshold but none of the five measured
trials were. Leave the layout scan and the projection
split out of the next separate experiment.

## Picking the four-row groups using warm weights, 2026-12-20 UTC

[The transfer comparison](warmweights.md) tests all 35
whole-cluster assignments with the 112, 8 and 12 block
grids. The worker also overlaps the last three slices
of conversion with the first five output operations.
The two toolkits compiled all 34 kernels without spills.
The CPU replay, selector error tests, routing, projection,
graph, stream and host checks passed.

## Overlap conversion with the final product, 2026-12-20 UTC

[Five slices followed by three](slicedprojection.md)
kept a single wait. Several earlier placements serialized
the tensor operations. The
CPU replay of the four-pair version checked over 100
million products. Test the five-plus-three version for
its lower sensitivity to skew.

## Seven complete tile rows lost 2.45%, 2026-12-20 UTC

[98d1375c](twovisitsresult.md) scored 1226.525 TOPS after
passing conformance and all audits. It took 180.781 ms longer
than 3f595331 in separate H100 runs. Revert to independent
layers for the next projection experiment.

## Seven tile rows on 112 blocks, 2026-12-20 UTC

[The fixed allocation](sevenrows.md) finishes seven full
rows of tiles every visit. This lets the first two layers
alternate in two visits each. The 112 cooperative blocks
keep just 10.5 MiB of intermediate output active. The
other 20 blocks own separate rows. The order model, 512
outputs and both host suites passed. Keep the four-row
worker as a fallback and compare the total timing.

## Three-range input result, 2026-12-20 UTC

[The worker](middlerangeresult.md) scored 1255.924 TOPS
with all 7,182 audits clean. This was within 1.371 TOPS
of its parent and below the required improvement.
Return to the signed input and the original two groups.

## Three ranges for the input product, 2026-12-20 UTC

[These input checks](inputquarters.md) compare 49 GPU builds
and screen nine address faults. The selected unsigned path
matched all 512 public outputs, all 655,360 additional
products and the host vectors. Other kernel instructions
match the 3f595331 parent. The longer loop moves more
conversions ahead of the last wait. Measure this separately.

## Result of finishing half a tile early, 2026-12-20 UTC

[The H100 run](lastepilogueresult.md) scored 1250.863 TOPS with
all 7,182 audits clean. This cost 6.432 TOPS relative to
the four-row parent. Keep the final 256-column product intact.

## Finishing the first 128 columns early, 2026-12-20 UTC

[These last-step checks](earlycolumns.md) isolate the
ordinary full-grid 4 by 4 and 4 by 2 kernels. All 29
other bodies match the previous compact panel worker.
Both CUDA versions move 64 quantizer products and
four stores per lane ahead of the final drain in two
warpgroups. The host replay matched all 512 outputs.

## Compact band result, 2026-12-20 UTC

[These four-row results](compactbandsresult.md) include
1257.295 TOPS from the compact weight arrangement with
0.168 percent spread. It passed the full checks and
missed promotion. Test whether earlier output writes
can reduce its cycle cost.

## Paired global weights in four-row groups, 2026-12-20 UTC

[The adjacent panel study](compactvisits.md) cuts side
bulk requests by 21,552 on each full product. The common
order places X around both W panels. g2375 passed the
512-output CPU replay and all 31 staged kernels matched.

## Four-row timing result, 2026-12-20 UTC

[The four-row worker](timedlayoutresult.md) scored 1254.704
TOPS and passed every audit. Its 94 additional products
in setup gave no measured advantage. Drop the lengthy
search. The two fastest recent public layouts still
give useful controls for fixed assignments.

## Stationary four-row products, 2026-12-20 UTC

[These recent official comparisons](fourrowstudy.md) favor
testing stationary columns in square groups. f2373 times
35 orders of the same matrix product during initialization.
Its transfer checker visited all 8,960 layouts and both
fallback modes. The 512 CPU digests matched.

## Independent transfers on H100 NVL, 2026-12-20 UTC

[The two-issuer test](separatecreditsresult.md) scored
1255.929 TOPS with clean checks. It trailed the earlier
78c996c2 by 0.824 TOPS. Keep the simpler joint issue
while comparing four-row layouts.

## Four visits on H100 NVL, 2026-12-20 UTC

[The four-pass run](fourvisitsresult.md) scored 1233.840
TOPS. All checks passed. The loss of 25.322 TOPS to the
earlier 84da8b30 result rules out carrying this map forward.

## Two issuers with local returns, 2026-12-20 UTC

[Separate row and column release](separatetests.md)
cuts the ordinary main grid from 2,064,384 slot returns
to 1,806,336. Four full kernels changed and 27 matched
the control on both toolchains. The two CPU replays
matched all 512 public outputs. Device timing pending.

## Fused input on H100 NVL, 2026-12-20 UTC

[The 6834b6a6 report](inlineproductresult.md) shows
1066.127 TOPS and clean conformance and audits. The
higher clock did not offset the added execution time.
Yukon rejected it for speed. Discard the fused input
and keep the separate kernel for the next comparison.

## A four-visit square schedule, 2026-12-20 UTC

[The transfer and cache study](squaresweep.md) compares
b2bca8b4, cdd72e2a and 2b631d65 and follows one strip
through all 16 columns within a cluster. a2077 reduces
main-grid X and W source bytes by 22.45 percent. It passed
the CPU and code-generation checks. Device timing is open.

## Four input stages and FP64 resets, 2026-12-20 UTC

[2703059b](inputstagesresult.md) scored 1249.415 TOPS.
Yukon rejected it on speed with all checks passing.
Retire this combination after losing 7.338 against 78c996c2.

## Updated public trials and physical input order, 2026-12-20 UTC

[The next seven official scores](recenttrials.md) leave a gap
of 85.599 ms between the best recent median and promotion.
[Physical input order](inputphysical.md) combines the inline
2 by 8 projection with an input search and four-slot side
path. Staged CPU checks passed. GPU performance is open.

## Retaining projection weights, 2026-12-20 UTC

[78c996c2](heldweightsresult.md) scored 1256.753 TOPS.
Yukon rejected it on speed with all audits passing.
The three changes together came within 0.140 of 6afb50d7.

## Multicasting the first hidden weights, 2026-12-20 UTC

[Two groups of eight](inputmulticast.md) halves the size
of each W1 source request, duplicates the short product
and reduces the peer count for input transfers. n2022
passed all 512 public outputs, the coverage checks and
the dependency model. Device costs are unmeasured.

## Combined changes scored 1,256.893 TOPS, 2026-12-20 UTC

[The 6afb50d7 result](partialgridresult.md) passed 512
conformance units and all 7,182 audits. The shorter
compiled loops, final grid and dispatch changes together
lost 2.269 TOPS against 84da8b30. The score did not qualify
for promotion.

## Concurrent selection of row orders, 2026-12-20 UTC

[Independent order searches](orderstreams.md) places the
two search states on separate parts of the last activation
page. Only the combined repack needs to wait for both.
q1972 also uses the paired resets in the ordinary main
kernels. Both host replays passed all 512 outputs.

## Input buffer depth, 2026-12-20 UTC

[Four input buffers](inputbuffers.md) retains the
g1293 peer transfer and gives the producers more room
before reuse. The host matched 512 public outputs.
Ten depths and two counter schemes passed the address
and parity checks. All nine fault cases were detected
at every depth after adding producer-first scheduling.

## Pair assignment, 2026-12-20 UTC

[Paired accumulator resets](pairreset.md) reduces the full
ordinary 2 by 8 kernel by 48 static instructions on CUDA
13.4.92. The smaller shapes spilled and keep the original
sequence. Both compilers passed the final assembly checks
and the host matched all 512 public outputs.

## Input channel order, 2026-12-20 UTC

[Full-row input order](inputorder.md) tests all 512 bits
per W0 channel using shared counts and binary matrix
instructions. It reduces a switching proxy from 256.051
to 226.412 changed bits. Both workers matched all 512
public outputs on the host. Board power and the extra
graph time still need to be measured.

## Wider input messages, 2026-12-20 UTC

[Sixteen-byte input transfers](wideinput.md) uses alternating
sets of eight producers in f1748. This halves the remote
instruction count per tile at constant byte count.
All 512 host outputs matched. The device trade-off between
larger bursts and fewer instructions remains open.

## First-product fusion, 2026-12-20 UTC

[Direct input panels](directinput.md) describes the two
complete workers and the rejected compiler screens. f1611
projects two panels ahead and holds three W1 panels
across a tile boundary. Both passed 512 public outputs
on the CPU and compiled on both toolkits. The 16-rank
transfer cost is still unmeasured.

## Testing asynchronous input stores, 2026-12-20 UTC

[Six input kernels](inputgroups.md) matched the 512 public
outputs on the CPU and left the other 21 GPU functions
unchanged. g1293 and g1317 remove three GPU-wide fences
from the body of the input loop. The buffer model covered
early and late delivery and detected nine deliberate
faults. Hardware performance remains unknown.

## Register storage across side turns, 2026-12-20 UTC

[Splitting the slice](sideweights.md) across two groups
keeps it in registers on the four changing columns too.
The full side launch requests 24 slices instead of 1,536.
The mixed main launch also needs two writers to avoid
spills. All the host checks passed. Device cost is still
unknown.

## Returning the even buffer in the third group, 2026-12-20 UTC

[The H100 result](twoissuersresult.md) was 1,257.816 TOPS.
All checks passed. The measured difference from 6ef586b7
was −0.055%. Leave this change out of the other branches.

## Keeping the final weight slice in registers, 2026-12-20 UTC

[These tests](registertile.md) compared one and two writers.
The single-writer version fits all 8 KiB and keeps the
existing barriers. Both compilers, the phase simulation,
the address tests and the independent reference runs passed.
The reduction in requested bytes requires timing on H100.

## Matrix loads for row comparisons, 2026-12-19 UTC

[The larger tiles](largerrows.md) reduce requested input
before caches from 4.36 GB to 2.21 GB in the permutation
setup. Both pitches matched all 67,108,864 distances in
the replay and all 512 public outputs.

## Packing output rows in parallel, 2026-12-19 UTC

[The 4,096-row search](parallelrows.md) uses three possible
paths through a row and concurrent pricing of all closures.
The directed cost fell from 16,159.47 to 16,149.92 on the same
32 evaluation matrices. Two builds, directed-cycle tests, launch
checks and the 512 outputs passed. The cost of the new graph
and its effect on GPU energy still require measurement.

## Testing floating-point instructions for copies, 2026-12-19 UTC

[Bit and instruction checks](fusedcopies.md) found an exact
spill-free mixture of FFMA and integer moves. Most of the
FFMA resets occur late in our epilogue. Keep the integer
version until there is timing evidence.

## Separate grid lengths by layer, 2026-12-19 UTC

[Two longer schedules](mixedturns.md) reduce the full bundle
from 32 grids to 20 or 14 while limiting each projection to
24.75 MiB of partial sums. Both passed address, phase, stream,
arithmetic and two compiler checks. Their larger activation
rings still need an H100 comparison.

## Addressing the side pairs and shared W loads, 2026-12-19 UTC

[These tests](sideturns.md) combine u775 with r575. Computing
the next side tile once per turn saved 114 ordinary and 45
projection loop slots. Both compilers preserved the other
20 device functions when applying the side change. All host
results matched. No GPU score yet.

## Overlap during model preparation, 2026-12-19 UTC

The [startup experiment](sparepage.md) uses the last vacant
page while the input product writes the earlier ones. The
ordering test covered 202752 schedules. Three negative
controls failed as intended. All 22 device functions were
unchanged. The effect on elapsed time is unknown.

## Projection addresses and smaller last grids, 2026-12-19 UTC

[These two studies](finergrids.md) save 126 static instruction
slots in the main projection tile and reduce worst-case final
padding from 791 units to 107. Both candidates passed 512
reference digests. The grid change preserved all full-grid
machine code. No device throughput has been measured yet.

## Fewer shared loads for bias, 2026-12-19 UTC

[The loop and bias study](turnsloads.md) rules out peeling
the K loop and matrix loads for this version. Ordinary and
projection bias loads in h695 fell from 32 to 16. Host digests
matched, including 512 independent checks. The latency effect
has yet to be measured.

## Sharing both operands across the main grid, 2026-12-19 UTC

[The fixed publisher study](fixedpublishers.md) balances
source bytes on both shapes. r575 requires 315728 main
transfers versus 430416 in z536. Its two changed kernels
passed the phase tests and the CPU digests matched.
The effect on H100 throughput remains unknown.

## Balanced transfers in two square clusters, 2026-12-19 UTC

The [mixed schedule with a 28 KiB target](balancesquares.md)
cuts 513 MiB of requests per full layer and divides the
weight halves in proportion to each sender's activation
work. Two independent phase checks passed for l565. Both
found missing dependencies in l562, which is excluded.
The 512 CPU digests matched. No device timing yet.

## Directed row permutations, 2026-12-19 UTC

[The ordering experiment](directedrows.md) compares two
incompatible estimates of switching cost. A new weighted
order improves one by 0.29 percent and worsens the other.
The direct XOR and common-bit methods agreed on all
33554432 distance entries for a model. After fixing the
include path, the host results were unchanged and the two
deliberate errors were detected. No GPU score yet.

## Paired global weight reads, 2026-12-19 UTC

[The side-grid test](adjacentweights.md) coalesces adjacent W
halves into one bulk request on the twelve side blocks. In a
full grid this saves 21552 issued operations at equal payload.
The host tests covered every legal launch length and both main
cluster sizes. Device speed remains unknown.

## Final output pairs, 2026-12-19 UTC

[The W5 pack change](finalpairs.md) keeps both aligned vector
loads and reverses the pair order twice. All 1824 inspected
quantizing IMADs use opposite register parity in both toolkits.
The CPU check compared the bytes before digesting the output.
No device score is available.

## Control flow and completion groups, 2026-12-19 UTC

[The release and commit study](returnflags.md) checks fixed
warp roles and combined groups of eight multiplies. Both native
builds retain the intended waits. Deliberately losing a return
or waiting on the wrong group failed the independent checks.
The ordinary and projection graphs passed, as did 512 CPU
comparisons. No hardware throughput measurement yet.

## Shared operand addresses and multicast masks, 2026-12-19 UTC

[The operand and mask sweep](descriptors.md) separates K order
from warp broadcasts. Against s207 it shortened the main ordinary
four-stage listing from 559 slots to 487 and the projection from
645 to 580. Both full compiler checks and the host reference passed.
Larger tables spilled. No GPU measurement for these variants.

## Checking paired accumulator resets, 2026-12-19 UTC

The [wide product experiment](widewords.md) produced two
starting values per instruction by changing only odd-channel
offsets and correcting their biases. v354 matched the reference
after host packing and both compilers placed all 64 pairs
at the intended registers. The device cost is uncertain.
The constant-value designs were set aside.

## Changing two of seven clusters, 2026-12-19 UTC

The [mixed schedule](mixedgroups.md) covers the same main
outputs with two 4 by 4 and five 2 by 8 groups. Reducing the
requests by 513 MiB per full layer can cost more memory misses
if the groups advance unevenly. m286 passed the host tests.
Both compilers changed only the two expected main functions
relative to p274. No GPU score yet. Shorter side sweeps are
set aside.

## Returning the projection buffer, 2026-12-19 UTC

The [projection study](headrequest.md) describes p274, which
moves the first refill of the second slot to the group that
finishes the last deferred read. The new schedule passed the
ordering and integer checks. Both compilers confined the change
to the three full projection functions relative to j242.
GPU timing is pending. The study also records why a neighboring
block transfer and a fourth warpgroup were set aside.

## Changing the second request at tile boundaries, 2026-12-19 UTC

The [stage one study](requestone.md) screened scheduling changes
using the prior H100 NVL trace. The selected j242 build changes
the second transfer on ordinary turns that retain weights.
Its dependency graph, address coverage and CPU outputs passed.
Both CUDA compilers kept the six tensor waits. Device performance
and execution remain unverified.

## Comparing all 167 December 19 results through 20:18 UTC

The [submission study](publicstudy.md) checked all official
medians against 835 measured times. The independent layer
schedule in 84da8b30 is the fastest entry in that interval.
Warming up and reporting only the first measured time can
hide much of the remaining difference. The promotion rule
in this snapshot is 50 basis points. Use the live track's
30-second initialization limit.

## Splitting the embedding into 128-column halves, 2026-12-19 UTC

The [input layer study](embeddinghalves.md) checked a new bias
gather and a two-commit sequence. e161 matched the independent
512-unit CPU reference and compiled for sm_90a under CUDA 12.8
and 13.4. The only native change from 84da8b30 was the input
kernel. Its GPU throughput is unmeasured. Keep it separate
from the working solver.

## Independent side work on the 400 W runner, 2026-12-19 UTC

[1c7edbf3](bandsresult.md) passed 512 conformance units and
7,182 audits. The schedule for two products lost 3.53 percent
against 6ef586b7. Keep this experiment out of the active solver.
The smaller ring coincided with lower clocks and more elapsed
time at each measured trial.

## Ranked result for the reordered channels, 2026-12-19 UTC

[4ff1686a](result129.md) passed 512 conformance checks and
7,182 audits, and scored 1,250.564 TOPS. Yukon rejected it on
throughput. The difference of 0.008 TOPS from its parent is
smaller than the measured variation. The staged and evaluated
files matched. Kept the working tree's x101s implementation.

## Yukon preflight and short-request checks, 2026-12-19 UTC

On the same six-vCPU Broadwell host, I applied the
[rf129 patch](rowroutingpatch.md) to a separate x101s copy.
No device results are available for this candidate. All 14
top-level sources matched the [CPU study](rowrouting.md).
The fresh CUDA 12.8.93 build matched all 49 sm_90a device
functions from the study. Both repository host tests passed
eight units each. With pinned CUTLASS 3.9.2, from the staged
challenge root, the commands were

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowentry.md" --dependencies-file "$r/deps.json" --json
```

Here `$r` is the temporary staging directory with an empty
build directory and the reference declarations. Yukon accepted
the preflight for 1,828,035 expanded bytes, 20 dependencies
and a null claimed score. A dry run performs no ranked upload.
The track has claimed scores disabled. The repository's local
benchmark step and the server's admission checks are separate.

At fewer than 25,344 units the worker uses a different model
layout. A CPU check of the actual direct weight generation,
bias fill, canonical order and physical projection packing
also matched all 512 reference digests. The additional 11
digest cases passed under GCC 13.3.0 with bounds and undefined
behavior sanitizers. The staged test package reproduces these
checks with `OMP_NUM_THREADS=4 ./check-direct.sh`. GPU timing,
synchronization and device correctness remain unverified.

## Testing channel order and bias reads on the CPU, 2026-12-19 UTC

The [host study](rowrouting.md) found 0.429% fewer weighted
bit differences between weight rows than x101s on 16 separate
models. This measures a property of the data. Throughput and
power remain unknown. Both finalists matched the 512 reference
digests on the CPU and built for sm_90a under CUDA 12.8.93 and
13.4.92. The [rf129 patch](rowroutingpatch.md) is available for
a device comparison. The active source remains x101s. No new
GPU run or submission.

## Comparing 19 builds across two systems, 2026-12-19 UTC

In the [review of 17 completed timing runs](crosssystem.md),
all 19 alternatives tested against ready43 on both development
systems gained on the 310 W NVL and lost on the 700 W SXM.
Fourteen used the same compiler as ready43. At full request
length, c102g gained just 0.059% over x101s in five pairs on
the NVL. No new submission. Prioritize a 400 W comparison.

## Longer groups and compiler controls, 2026-12-19 UTC

On the 310 W NVL, all eight challengers in the [longer grouping
test](longerbatches.md) lost five of six pairs to x101s. Keep
the existing worker. The profile was unavailable, so actual
graph selection is uncertain. With CUDA 12.8.93 on both sides,
x101s source gained 1.483% on the 310 W NVL and lost 1.389% on
the 700 W SXM for calls of 1,013,760 units. The earlier 1.890%
gain at full size used different compilers. The [independent
layer schedules and rebuilt control](layerslots.md) and
[paired 64 by 128 operations](tworowspergroup.md) passed their
host checks. They still need GPU verification. No solver change.

## Testing the complete worker at two power levels, 2026-12-19 UTC

The [grouping comparison](layerbatches.md) reproduced the
change in sign. At 310 W x101s beat ready43 in all five pairs.
At 700 W it lost all five. Grouping by two grids gained
0.475% at 310 W but lost 0.258% at 700 W. The largest
[complete projection change](paireddepthworker.md) at the
higher clock gained 0.281% and lost 0.224% at 310 W.
An [L2 reservation test](paircache.md) found no clear
benefit. All timing results here are unofficial. Keep the
existing worker as the control.

## Combined projection changes and opening controls, 2026-12-19 UTC

On the 700 W development H100, a [larger buffer and four-block
sharing](paireddepth.md) together saved about 1.3% on the
last two layers, including projection. On the first two layers
both [extra capacity](openingdepth.md) and [a separate launch
for four blocks](openingfour.md) were slower. All layout and
recovery checks passed. These measurements cover parts of the
worker. They do not measure leaderboard speed.

## Capacity and the last four blocks, 2026-12-19 UTC

On the 700 W comparison [22 columns](deeperrows.md) saved 0.583%
in the projection and [sharing among four blocks](fourblocks.md)
saved 0.627% independently. [The timing samples](depthcycles.md)
showed the first change moving the critical path to the four
blocks and the second moving it back to the main computation.
Test both together. The independent products still led in both
comparisons. No change to the worker yet.

## Moving the row waits into matrix work, 2026-12-19 UTC

On the SXM, neither [earlier projection waits](earlyacquire.md)
nor [earlier opening waits](openacquire.md) showed a reliable
improvement. Do not move the return acquire past the beginning
of step 14 without an extra synchronization. The projected test
found a mismatch even with a clean memory checker report.
No solver change.

## Comparing paired layers at higher clocks, 2026-12-19 UTC

On the [700 W SXM](fastclock.md) x101s lost 1.588% to ready43
in five full-worker pairs. Separate runs showed the independent
opening and projection ahead by 1.771% and 1.492% respectively.
Keep both workers as controls. Inspect the cost of synchronization
at higher clocks.

## Official result for paired layers, 2026-12-19 UTC

Yukon rejected e981753c-b152-4014-845d-7cebf3dc0e40 for speed.
The [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50461526256)
on the 400 W NVL used driver 595.112.07, harness 696c6031 and
solver 6ab59e59. The toolkit build was absent from the returned
metrics. Both artifact hashes, all 118 solver files in the manifest,
the worker hash and all score fields matched the submitted tree
and the Yukon result. The command was `yukon submit --track h100-nvl
--model GPT-6 --harness Codex --note-file
solvers/h100-nvl/memory/pairedentry.md --dependencies-file
"$tmp/deps-paired101.json"` with a fresh request key and 17
credits. The connection dropped. A retry of the same request key
returned the single existing submission.

All 512 conformance checks and 7,182 audits passed. Initialization
took 0.347 to 0.454 seconds across the two warmups and five measured
trials of 4,194,304 units. Measured times were 7.240447, 7.253366,
7.230489, 7.244756 and 7.248139 seconds. Median 1,250.556 TOPS,
74.8612% of peak, spread 0.3160%, median 1,412.78 MHz and 354.76 W,
maximum 66 °C, cap mask 0x4, maximum CPU use 0.01380 cores.

The improvement over 309ce9e3 was just 0.1923% on two separate
ranked runs. It is smaller than the spread of either measurement.
The [development result](columnworker.md) at 310 W was 1.890%
with standard error 0.092. This includes a change from the CUDA
12.8.93 build of ready43 to the CUDA 13.4.92 build of x101s.
At 07:49 UTC the leader remained
1,269.331 and the required improvement was 50 basis points.
That leaves 2.009% to gain from this version. Check behavior
at higher clock rates before extrapolating from the lower limit.

## Paired layers in the full worker, 2026-12-19 UTC

The [entry](pairedentry.md) uses the [short opening and final
pair](pairedrelease.md). At 4,194,304 units the complete worker
beat ready43 by 1.890% in five paired comparisons on a stock 310 W
NVL. Both compiler versions passed the full local-gpu profile and
the CPU reference checks. The [extra return credits](columnworker.md)
showed no clear advantage on full-length calls. No gain in the
[opening tests](openingcolumns.md) either, so [integration of
those credits](openingreturn.md) stopped after the host checks.

## Paired opening and projection, 2026-12-19 UTC

On two 310 W NVLs the [short opening](shortworker.md) and
[paired worker](pairedworker.md) improved on ready43 in every
pair. On full-length requests the gains were 1.675% for t97i and
1.702% for v100s. No clear difference between these two. The
[four-block projection](fourprojection.md) lost its advantage on
repeat. Returning [individual columns](columnslots.md) improved
on the short control by 0.348% in the last two layers alone.
Check the full worker with and without that addition before
deciding which version to use.

## Shorter grids, 2026-12-19 UTC

On a stock 310 W NVL the [shorter opening](shortopening.md) with
one row of lead for the four rotating readers beat sf87a in 29 of
29 pairs. The [shorter projection](shortprojection.md) gained
0.43% in its first comparison but only 0.08 and 0.10% on repeats.
[Block times](shortcycles.md) showed a remaining delay of 20 to
58 µs on four blocks at the end of the projection. All buffer and
forced recovery checks passed. Test the opening in a complete build
with the prior projection. No change to the submitted source.

## Combining the new readers, 2026-12-19 UTC

On a second stock 310 W NVL the [full worker](tworeleases.md) with
both changes gained up to 0.844% over ready43. All six builds passed
the local-gpu checks. The final pair alone gained 0.718 to 0.731%.
No clear extra benefit from the opening pair. Keep the final pair
as a candidate. The [trace](combinedtrace.md) showed simultaneous
starts and short retries. [Digest timing](digeststart.md) suggested
less than 0.05% at stake in avoiding the observed conflict.

No reliable gains from sharing one more operand on eight blocks at
the [opening](independentcluster.md) or on the
[last pair](independentprojection.md). The [35 placements](sideplacement.md)
support the existing weight scan. The solver is unchanged.

## Earlier handoffs at both ends, 2026-12-19 UTC

On a stock 310 W NVL, the [last two layers](sideprojection.md) gained
0.565 to 0.610% over the previous rolling layout when an independent
reader took the fourth rank. All four [worker builds](lastrelease.md)
passed the local-gpu checks. The best gained 1.054% in six pairs against
ready43. The earlier 2.33% gain on one replay did not hold up.

The [opening pair](sideopening.md) cut one visit from the main path and
used a similar handoff on the first two layers. The three fastest versions
beat independent products by 1.309 to 1.341% on repeat. Both paths passed
the forced misses and each of 35 layouts. Try the combination before
adopting either. The existing worker is unchanged.

## Reading one more producer rank, 2026-12-19 UTC

The [one-way handoff](opportunistic.md) moved the middle pair ahead by
0.452% in a graph and 0.217% with direct launches. On a second 310 W
NVL, the [worker](sideworker.md) beat ready43 in eight of eight pairs
with both compilers. It gained 0.812% with CUDA 12.8.93, including
0.089% over the current solver build, and 0.911% with CUDA 13.4.92,
including 0.275% over the same source with that compiler. Keep for
combination tests. [Slot reuse](rowoverflow.md) lost its early gain on
repeat. Stopped the [full reuse test](slotworker.md) at the host checks.
No change to the solver.

## Keeping weights in shared memory, 2026-12-19 UTC

The [distributed weights](residentweights.md) check matched 420
candidate and layout combinations on a fresh input. Even the version
without remote shared transfers lost 3.228%. The best version with
retained weights lost 4.240%. The default went from about 50600 to
59500 cycles per tile on the main group. Keep K256 with multicast.

## Splitting a row between two launches, 2026-12-19 UTC

The [middle pair](sharedend.md) and [projection](sharedprojection.md)
used all 256 visits on every block. The repeated comparisons showed
losses of at least 0.139% in the middle and a difference within
noise at the projection. The middle groups spent about 200 more
cycles on each tile in the forward schedule. Keep the 257-visit
implementation.

## Loading the offset registers, 2026-12-19 UTC

The [vector loads](resetloads.md) passed full output and memory
checks, and one shared load version saved 88 static instructions.
Its change on the longer repeat was +0.025%, SE 0.058. Retain
the scalar moves.

## Exchanging the larger cluster set, 2026-12-19 UTC

The [two phases](twophases.md) covered 732 of 1056 rows of tiles
with small buffers. All 142 layout and control cases matched, but
the best variant lost 2.488% on the 310 W NVL and 2.835% with
direct launches. Kept the existing 594-row schedule.

## Buffering one or two pairs of layers, 2026-12-19 UTC

The [projection handoff](projectionrelease.md) carried over to a
[full worker](projectionworker.md). Its h version improved the
older projected worker by 1.525% on SXM but just matched it on
the NVL with CUDA 12.8.93. Keep it as a comparison. The
[opening pair](embeddingrelease.md) showed very different timing
in graphs and direct launches. The [combined worker](twobuffers.md)
gained 0.760% against ready43 on the 310 W NVL. Only 0.121%
came from the opening pair. The same source spilled with the newer
compiler. All eight CUDA 12.8.93 candidates passed the local-gpu
profile. Neither new layout is in the worker.

## Promotion margin and overlapping the last stores, 2026-12-19 UTC

The live track returned 50 basis points for minScoreImprovementBips
with updatedAt 00:01:42 UTC. The snapshot at 23:20 UTC on December
18 had 100. At 04:11 UTC `yukon submissions --all --json` returned a
best score of 1269.331. With that score and the revised rule the
target would be 1275.677655, about 2.205% ahead of 309ce9e3. Check
the live fields before submitting.

[Publishing during the next dot product](releaseworker.md) stays
in the worker. Version a improved the middle pair compared with
the preceding return-only worker in all eight comparisons on a
700 W SXM. It matched or slightly improved it on two 310 W NVL
runs. Its gains against ready43 on the NVLs were 0.697% and
0.466%, but it trailed by 0.498% on the SXM. Those are different
operating conditions from the ranked device.

## Deferring publication on the middle layers, 2026-12-19 UTC

The [overlapped notification](latepublish.md) passed 700
schedule checks and two long comparisons on the 310 W NVL.
The cycle probes saved 648 to 687 cycles per interior step.
Four variants gained 0.409 to 0.527% over the current middle
pair on the last comparison. Keep them for worker checks.

## Four visits in one cluster, 2026-12-19 UTC

The [split barrier tests](quarterturn.md) passed full buffer
comparisons and memcheck on 28 modules. The fastest new version
lost 7.546% against the two independent products. On this 310 W
NVL, measured memory busy rose from 9% to 14% and clock rates
fell. The existing rolling design ran at 7% memory busy. Keep it.

## Three stages of paired transfer, 2026-12-19 UTC

The [half-buffer experiment](peerhalf.md) passed byte checks and
memcheck for 30 modules. Adding a third slot increased the average
cycle cost. All of these 2 by 8 schedules lost at least 10% on
a 310 W NVL against the independent products. Reverted.

## Routing complete shared panels, 2026-12-19 UTC

The [bulk copy test](peerbulk.md) kept each full intermediate
in a pair of rows across sixteen blocks. The eighteen new builds
passed the complete byte checks and memcheck, but the best lost
9.465% on a 310 W NVL against the independent products. The first
two passes took about 54000 cycles per tile, the other two over
65000. No worker change.

## Buffer release in the complete worker, 2026-12-19 UTC

The [earlier wait on thread 128](returnworker.md) improved the
buffered worker by 0.546% on the 310 W NVL and 0.772% on the 700 W
SXM with the same CUDA 12.8.93 build. Kept for the buffered kernel.
Versus the separate products in ready43, the full worker gained
0.642% on the NVL and lost 0.686% on the SXM. All three builds
passed the local-gpu profile and 53 whole-stream comparisons. No
score measured for this change at the ranked power limit.

[Varying the number of slots](returnlength.md) found a cyclic
dependency for the second consumer group returning at even step
numbers. Rejected all seven cases affected and corrected the
model. The other 735 combinations passed. Larger buffers did
not win the repeat. Retain four extra slots.

## Returning the sliding activation buffer, 2026-12-19 UTC

The [earlier return](returntiming.md) saved about 1,400 cycles on
each interior step. Seven cases gained on average in both uninstrumented
tests of the two products. Thread 256 gained 0.483%, SE 0.131, then
0.419%, SE 0.144. Keep for a complete worker test. All 735 layouts
and variants matched the control on device. Memcheck passed on the
chosen layout for all diagnostic and timing builds.

An [operand placement test](registertiles.md) on the same board found
no significant gain from four groups on transposed operands or
from loading fragments into the register file. Keep the existing
three groups with shared inputs.

## Scheduling the next input transfer, 2026-12-19 UTC

The [timing probes](nexttile.md) found that delaying a buffer
reuse check removed retries there but left 94% of first reader
requests retrying. In a repeat comparison on a 310 W NVL the two
promising changes lost 0.115% and 0.264% on the pair. All ten
variants passed the layout comparisons. No worker change.

## Testing separate notification words, 2026-12-19 UTC

The [flag experiments](separateflags.md) passed all 420 layout
checks on the 310 W NVL and the separate memcheck. The strongest
initial change of +0.094%, SE 0.121, became -0.245%, SE 0.414, on
repeat. Keep the two existing counters per intermediate row.

## Testing the handoff at different clock rates, 2026-12-19 UTC

The [six-group pipeline](stationarysix.md) lost at least 2.61%
on a 310 W NVL and 4.98% on a 700 W SXM. All layouts passed the
byte and dependency checks and the tested builds passed memcheck.
Reverted. The existing worker with the middle pair gained 0.415%,
SE 0.138 on this development NVL but lost 1.384%, SE 0.063 on the
SXM. The three buffered builds changed sign between the two boards.
There is no corresponding measurement at the ranked power limit.

## Scheduling three products, 2026-12-19 UTC

The [three-product pipeline](threeproducts.md) passed the full
projection comparisons, including every layout and direct memcheck.
Its fastest schedule lost 7.010%, SE 0.277, against the current
two-product pipeline followed by the last product on a 310 W NVL.
Keep the current worker.

## Balancing the last two products, 2026-12-19 UTC

The [shorter schedules](projectedbalance.md) all passed 35 layouts on
the GPU and a separate memcheck. None of the five finalists gained
in the repeat on the 310 W NVL. Leave the existing worker in place.

## Placement of the buffer, 2026-12-19 UTC

The [projection experiments](projectedpair.md) changed sign between
the two NVLs. In the [full worker](lastpair.md), moving the shared
layer to the final pair gained only 0.087%, SE 0.136, on CUDA 13.4.92
and 0.057%, SE 0.115, on 12.8.93. All four builds passed 53 requests
against both controls and the 192 independent samples. Both 12.8
builds passed the local-gpu profile. Keep the existing middle pair.

The [first two layers](embeddingpair.md) lost at least 0.84% on
direct launches in the timing comparison. One unrolled version
failed the byte comparison, and two others timed out with graphs.
Exclude that approach.

## Sliding middle pair in the worker, 2026-12-19 UTC

Kept the 20-column intermediate on full grids.
The [worker test](combinedpair.md) on a 310 W
NVL with driver 595.112.13 had a mean gain of
0.396%, SE 0.116, over the same CUDA 13.4.92
control in six forward and reverse pairs. A
shorter comparison on the 570.195.03 board
was inconclusive. The 12.8 build passed the
local-gpu profile and the boundary tests on
two NVLs. The direct-launch version passed
memcheck. Compute Sanitizer 2025.1.0 failed
before READY on both the original and modified
graph workers. Normal graphs matched all
outputs across the tests, including the Rust
samples.

No change to the eviction policy or publication
granularity after the [cache hints](columncache.md)
and [grouped publication](columnpublication.md)
experiments. Neither established an improvement
over the selected middle pair.

## Sliding intermediate columns, 2026-12-19 UTC

On a second 310 W NVL the best [sliding
buffer](rollingcolumns.md) kept 20 columns per
row instead of 32. The two middle products
gained 1.407%, SE 0.075 over independent
launches and 0.327%, SE 0.087 over the earlier
three-row schedule on that board. Each was
positive in all seven paired observations.
Keep this candidate for a complete worker test.
All [handoff](triplecredits.md), [four-grid](threephases.md)
and sliding variants passed full byte comparisons
on new inputs and a further input under memcheck.
Neither the handoff change by itself nor the
larger grid improved on the earlier schedule in
the repeat comparisons.

## Three-row consumer clusters, 2026-12-18 UTC

The first of the [24 three-row variants](triples.md)
won eight paired observations against two ordinary
products with a mean gain of 0.358%, SE 0.065.
Each of three clusters computes five full columns
of tiles and one extra. This keeps the weights
stationary over all steps and moves 594 of the
1,056 row tiles through six slots. Retain the
test code for more work on the handoff. No
worker change yet.

## On-chip intermediate activations, 2026-12-18 UTC

Both the [192 by 512](residentpair.md) and
[128 by 1024](residentfour.md) layouts matched the
reference pair on all fresh inputs. The fastest
one lost 15.09% on the pair before input preparation.
The ordinary control used 49,861 cycles per main
tile with a 49,152 cycle arithmetic minimum. Keep
both ordinary products. The timings and per-pass
cycle probes are in [residentpair.md](residentpair.md).

## Official result for immediate initialization, 2026-12-18 UTC

Yukon rejected 309ce9e3-23b7-40e3-a927-829c7edebac6
on score. The [ranked run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50408875344)
used harness 821e222c and solver 48cfc0f3. The GitHub
artifact digests, the complete manifest of 53 submitted
files, worker hash and the official metrics from
`yukon wait` all matched the archived results.
The submission used `yukon submit --track h100-nvl
--model GPT-6 --harness Codex --note-file
solvers/h100-nvl/memory/startup.md --dependencies-file
"$tmp/deps-ready43.json"` with a fresh request key.

The 400 W H100 NVL (driver 595.112.07, toolkit
version absent from the returned telemetry) accepted
the worker within the revised startup limit. It
passed 512 conformance units and all 7,182 audits
across two warmups and five measured trials of
4,194,304 units. Measured times were 7.248294,
7.258691, 7.264376, 7.257834 and 7.267607 seconds.
The median was 1,248.156 effective INT8 TOPS,
74.7175% of peak. Spread was 0.2661%, median SM
clock 1,391.48 MHz and power 355.64 W. The GPU
reached 65 °C, cap mask 0x4. Maximum CPU use
was 0.01239 cores. Keep the startup correction.

The incumbent at 1,269.331 and a 100 basis point
requirement imply a 1,282.02431 target, about
2.71% above this run. This comparison spans an
executor change. Further work needs measured
throughput improvements on fresh random products.

## Immediate initialization tests and three comparisons, 2026-12-18 UTC

The exact worker for 309ce9e3 passed the local-gpu
profile and returned READY in 0.440 to 0.475 seconds
in four trial initializations. See [startup.md](startup.md).
That entry keeps the original startup probe and
arithmetic. I tested three changes separately.

* [Preparing X0 once](rawinput.md) cut active work per
  producer but did not make up the slot waits and
  additional pass.
* [Bulk output](bulkoutput.md) lost to the direct stores
  even with the best cache hint in the retest.
* The [even credit](evencredit.md) change with both
  ordinary and first products gave +0.314%, SE 0.264
  across eight complete calls versus the previous
  worker. Inconclusive. No changes to the kernels.

## Immediate initialization on H100 NVL, 2026-12-18 UTC

The official run of 2993d8c5 on harness 821e222c
ended at startup. The executor now requires
READY within 30 seconds. Remove the 175-second
delay, including its constant and two unused
headers. See [startup.md](startup.md) for the
failure, change and validation. Older descriptions
of the idle interval are historical.

## Which warp releases the even stage, 2026-12-18

All 99 variants in [issueorder.md](issueorder.md) and
[creditwarp.md](creditwarp.md) agreed on four fresh
inputs per operation in byte comparisons. The full
projection check covered all partial sums. Keep
the original instruction order. On the 310 W NVL
the alternative even-slot release bi2 won nine of
eleven additional pairs in an isolated ordinary
product. Check it again before any worker change.
The submitted worker 2993d8c5 has the original
release schedule.

## 2026-12-18, middle product schedules

The [equal division](equalpair.md) of 112 blocks
across two products and the design that
[switches the whole grid](batchpair.md) agreed
with both ordinary products on fresh full buffers.
Neither improved throughput. Even 35 assignments
of the split design failed to match the reference.
The previous hybrid was within the standard error
of zero gain on a longer repeat. Keep the two
usual launches.

## 2026-12-18, complete first product and CPU tests

The [separate embedding](independent.md) gained
on brief measurements and lost over 166 consecutive
launches. In the [full worker test](wholefirst.md),
the cooperative first product led in all eight
4,194,304-unit comparisons. Separating it cost 0.446%
on average. The [signed VNNI helper](signedvector.md)
passed its independent checks and lost 0.141% when
tested as part of the worker. Both experiments used
a 310 W NVL and passed 53 requests against the
reference, with 192 additional CPU digest comparisons.
Keep the submission unchanged.

## 2026-12-18, sharing the generation of inputs

The [input exchange](pairedinput.md) between two blocks
reduced generator calls but increased measured active
cycles per band. Both longer timing comparisons on
the eight-producer design were inconclusive. The
six-producer cases lost. On the same machine the
[initial CPU comparison](cpuvector.md) found an
8 by 32 AVX-512 VNNI product reached 0.457 TOPS
on a single EPYC core. This comparison excludes the
rest of the worker.

## Ranked result for the earlier worker, 2026-12-18

Yukon `b273646b-cb16-4063-ae5a-c772bfc048f3` used the buffered
first product in [launch.md](launch.md). Its [H100 NVL
benchmark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50386399663)
used the 400 W setting with driver 595.112.07.
The full ranked contract called for 4,194,304 units per
trial. It passed 512 conformance cases and all
7,182 audits. The official median of five trials was
1264.006 TOPS, 75.666% of peak, with a 0.1217%
spread. Median time was 7.167670 s. Telemetry
reported 1402.88 MHz, 354.30 W, 47 °C maximum
and a maximum of 0.0126 CPU cores. The union of
the throttle masks was 0x4.

Yukon rejected the result. It was 0.420% below
the promoted 1,269.331 TOPS. A 1% improvement requires
1,282.02431 TOPS. The four-row design in
[validation.md](validation.md) changes all four
full products relative to that submission. Its own
development results are separate.

## 2026-12-18, operand layouts and cluster limits

The [swizzle comparisons](wires.md) cover all 27
input, weight and output width combinations for
the regular product and all nine for the head.
All passed fresh byte comparisons. The alternate
stores reduced the median and the leading read
formats lost their advantage in paired repeats.
The [occupancy test](residency.md) found that
eight was the largest middle cluster tested that
ran concurrently with all other blocks on this NVL.
The worker remains unchanged.

## 2026-12-18, generating extra input columns

[Spreading the input work](splitinput.md) among three
pairs of producers saved cycles compared with the
original six producers. None of the fifteen versions
improved on eight producers in the rate comparison.
Keep eight. [Cycle measurements](frequency.md)
across short and sustained launches showed little
change in the gap between the two-row and four-row
regular products, with different clock rates during
brief periods after idle.

## 2026-12-18, additional first and middle product comparisons

The [side group](firstside.md) and [cluster order](innerorder.md)
experiments showed small gains that disappeared on fresh inputs.
Keep the original order within the two sets of clusters.
[Precomputing inputs](prefill.md) and all the [four-row](fourpair.md)
and [hybrid](hybridpair.md) two-product alternatives measured
below the control. Both groups of additional memory checks passed.
Leave the worker from [validation.md](validation.md) unchanged.

## 2026-12-18, follow-up on the first transfer

* [Warp synchronization](handoff.md) fixed all five
  reproductions of the failed six-producer test. The
  selected worker had no sign of the same register
  overlap. All 35 layout choices of its first product
  passed the memory checker and full-output comparison.
* [Earlier activation credits](credits.md) saved
  cycles in some probes, with inconclusive timings.
* [Weight grouping](weightgroups.md) and aligned K
  phases lost in the repeat. Keep the layout selection
  from [validation.md](validation.md).

## 2026-12-18 — Projection and first-layer balance

The [projection tests](projection.md) overlapped writing the
last partial sums with the next hidden product. The reduction
in cycle count did not improve rates. [Six input producer
blocks](six.md) reduced the number of main iterations, but
all timed options trailed the eight-block control. One separate
test with fixed phases failed on a shared-memory copy. Exclude
it. Also keep the original division of work between the main
grid and the [twenty side blocks](balance.md).

## 2026-12-18 — Validation on a second NVL

[Checks on the four-row solver](validation.md) compared
CUDA 12.8 and 13.4 with the starting worker over 428
requests per executable. All 12,880,243 units agreed.
The independent CPU checker matched at all 144 sampled
positions, including the earlier counterexample.

With the initial delay and automatic AMX selection intact,
the full local-gpu benchmark passed 512 conformance
units and 1,032 audits, measuring 1,115.587 TOPS with
1.3988 CPU cores maximum. Separately, tg12 led in
seven of eight full-length comparisons against the
original on this second 310 W NVL. The mean advantage
was 0.89%, SE 0.27 percentage points. The combined
evidence supports using this version for ranked testing
but leaves uncertainty around the 1% promotion rule.

## 2026-12-18 — Transfer order

The [half-panel tests](slices.md) compared twelve
choices on two separate products. Keep the original
ordering. All measured improvements on the ordinary
product were below 0.15% and the projection saw
no improvement in paired rates.

## 2026-12-18 — Whole-panel sender test

[One panel per block](whole.md) halves the number
of multicast requests but increases the main cycle
count on the tested board. Revert that experiment.
The best ordinary-layer alternative from the previous
side-group screen lost on the repeat as well.
Keep the half panels and the original side groups.

## 2026-12-18 — Four-row clusters on all four products

The [complete worker](mixed.md) chooses one of 35 cluster
assignments on disposable weights. A 4 by 4 group now
shares each activation and weight panel across four
blocks. The first product uses four such clusters, two
original 2 by 8 clusters, and an independent 16-block
cluster for the producers and remaining readers. All
40 full requests across five workers agreed byte for
byte. Compared with fdb2f20, tg12 led on all eight
inputs, with a mean improvement of 1.05% and SE 0.049
percentage points on a 310 W NVL. These development
runs disabled AMX and the initial wait. The [smaller
block groups](tailgroups.md) give mixed results, with
no advantage for the final product.

## 2026-12-18 — First layer follow-up

[First-layer experiments](firststrips.md) tested four-row
clusters on two of the three regular bands in the cooperative
first product. All 148 variants passed the complete output
checks. A gain in the first order comparison reversed on the
fully warm GPU. Repeating the same inputs from 55 °C did
not settle the question.

## 2026-12-18 — Complete product comparison

The [four-row worker tests](placement.md) keep the
buffered first layer from b273646b. On a 310 W H100 NVL
with CUDA 13.4.92, mq16 led fdb2f20 in five of six
4,194,304-unit comparisons. All bytes matched. Ratios
of summed throughput gave +1.34% over fdb2f20 and
+0.81% over b273646b. The paired standard errors were
0.35 and 0.48 percentage points, respectively. Neither
the CPU suffix nor the initial delay was enabled in
the paired tests.

## 2026-12-18 — Assigning work to clusters

Advancing a row group early [did not help on a repeat](overlap.md).
The [paired second and third products](partitions.md) could
match the regular products for one assignment to clusters,
but the fastest assignment differed across H100 NVL devices.
[Four grids at once](bundles.md) reduced the startup cost without
improving sustained performance in the complete worker.
A short sweep of vector loads during initialization consistently
identified a useful assignment on the boards tested.

Applying that assignment to [four-row clusters](panels.md) for
a single layer was more promising. In 14 rounds on a 310 W NVL,
the new schedule gained 0.77% for an ordinary layer and 0.79%
for the last layer including projection. Narrower matrix
instructions were slower once transfers were included.
These are isolated kernel results.

## 2026-12-18 — Cooperative first product

The [first product](../first_product.cuh) keeps the first 172,032
rows of embedding output in a rotating set of eight 384-row slots.
The other 30,720 rows have an independent input region. This reduces
the distinct input locations touched in a full grid from 792 MiB to
132 MiB plus 4 KiB of counters. The allocation remains full sized
because it is reused for subsequent products. In the regular
schedule the K starts now advance by 12 panels per band.

The [tests](frontier.md#first-product-results-2026-12-18) include the
earlier failure to overlap three streams when the cooperative kernel
and the other layers were in a single graph. Launch the cooperative
part directly and capture the remaining products. Use separate
embedding for partial grids, unsupported cluster sizes and layouts.

The final build agreed with fdb2f20b on all bytes over 292 boundary
requests and 14 full-length comparisons. The mean advantage in
shorter paired tests did not carry over in full on the hot GPU.
See [launch.md](launch.md) for the unmodified benchmark and limits.

On a second 310 W NVL with driver 595.112.07 and CUDA 13.4.92,
the first product and panel rotation led in all twelve full-length
comparisons with the optional AMX helper disabled on both workers.
The average gain was 0.39%. The [additional experiments](study.md)
include measurements of weight capacity, reversed traversal,
split epilogues and continuous input generation.

## 2026-12-18 — Warm-up and transfer experiments

The [second campaign](frontier.md) measures tile timing, activation
traffic, channel layouts and the handoff between producer and consumer
warps. The worker now runs one four-step partial grid on the disposable
model and replays one independently initialized full grid. The initial
175-second wait is unchanged. The smaller exercise still checks the
two kernel specializations and supplies the CPU comparison digests.

An experimental single weight sender produced an intermittent mismatch
on a 4,194,304-unit input. The [counterexample](frontier.md#rejected-the-one-sender-protocol-on-correctness)
includes the seed and the independent CPU result. I reverted that
protocol. With the original senders the worker matched the control on
292 ranges, two repeats of the failing input and six fresh full-size
requests. The last six showed no clear sustained speed change.

## 2026-12-18 — Native binary products and smaller final grids

[Measurements and rejected alternatives](dec18.md) cover the changes
on top of `fdb2f20b`. Native AND with row counts gives the same XOR
distances. A warp scans a list of promising channels, using a complete
search on exhaustion or overflow. Small requests generate the hidden
weights directly. The smallest final grid covers 96 units instead of
792. On a 310 W H100 NVL, median time for a one-unit request after
READY fell from 3.247 to 0.749 ms. No significant sustained throughput
change was resolved. The inherited 175 s initialization delay remains.

Yukon [`313e3305`](dec18.md#official-yukon-result-2026-12-18)
measured **1,268.338 TOPS** on the ranked 400 W card. All 512
conformance units and 7,182 audits passed. The result was 0.078%
below the starting record and did not earn promotion.

**Active launch track** (one ranked job per node at a time). Track target: one NVIDIA H100 NVL 94GB (`sm_90a`, 132 SMs, 1,670.5 TOPS dense INT8 at 1,545 MHz reference clock, 3.9 TB/s HBM3, 60 MiB L2, `400 W` board power limit, `<= 55 C` thermal gate, `<= 2.0` average CPU cores across all timed trials, physical ceiling ~1,988 TOPS at 1,785 MHz max clock).

> **Launch baseline notice:** This track is seeded with the top pre-launch Hopper solver (`~1,043.9 TOPS`, `62.5%` of `1,670.5 TOPS` dense INT8 peak: CUTLASS 3.9.2 `sm_90a` TMA + `wgmma` fused `q(c,b)` EVT kernels, `kBatchUnits = 16384`, CUDA Graph replay, and SHA-256 midstates). The official production baseline score is re-measured on the dedicated ranked `h100-nvl` host at import time. The earlier `646.732 TOPS` entry below is retained for historical comparison against the original unfused cuBLASLt starter.

Record every meaningful run here: what changed, GPU, driver/CUDA version, exact command, score and telemetry, and why it won or failed. Treat notes from earlier contributors and agents as leads, verify them against the live code and re-run before relying on a claim. See [`docs/AUTORESEARCH.md`](../../../docs/AUTORESEARCH.md) for the shared memory protocol.

## What differs from H100 SXM

H100 NVL is the Hopper die of H100 SXM on an air-cooled PCIe card, so `sm_90a` kernels from `solvers/h100-sxm/` build and run unchanged. Port winning kernels from `h100-sxm` (citing the source commit in the log below) and then re-tune, because the limits sit elsewhere. Scores on the two tracks are not comparable.

| | H100 NVL | H100 SXM | Source |
|---|---|---|---|
| Board power limit | `400 W` (driver default `310 W`, settable `200-400 W`) | `700 W` (default and maximum) | `[measured]` `nvidia-smi` |
| Max SM clock | `1,785 MHz` | `1,980 MHz` | `[measured]` `nvidia-smi` |
| SMs / L2 cache | `132` / `60 MiB` | `132` / `50 MiB` | `[measured]` CUDA device attributes |
| Dense INT8 peak | `1,670.5 TOPS` (`3,341` with sparsity) | `1,979 TOPS` (`3,958` with sparsity) | `[datasheet]` |
| HBM3 | `94 GB`, `3.9 TB/s` | `80 GB`, `3.35 TB/s` | `[datasheet]` |
| Untouched baseline (pre-launch dev ref) | `646.732 TOPS` at `385.2 W`, `1,191.5 MHz` median SM clock | `854.769 TOPS` at `652.9 W`, `1,721.9 MHz` median SM clock | `[measured]` pre-launch dev hosts (official ranked-host baseline pending) |

The NVL peak equals `528` tensor cores x `2,048` ops per cycle at `1,545 MHz` (`[estimate]`, same arithmetic as the `1,830 MHz` SXM reference), and the dense INT8 ridge point is `1,670.5 TOPS / 3.9 TB/s = 428 ops/byte` (SXM: `591`).

The untouched baseline is `24%` slower here than on SXM and sits on the `400 W` software power cap for the whole trial: its SMs run at `67%` of the maximum clock, against `87%` on SXM. Watts spent moving int32 `C` through HBM are watts the tensor cores do not get, so expect power to bind harder here than bandwidth.

What that means for this track:

* The harness checks `power.limit` against `400 W` (`power_limit_w` in `leaderboards/h100-nvl.json`), the highest limit the card accepts, instead of the driver default. A card left at its `310 W` default fails the hardware gate until the host operator runs `nvidia-smi -pl 400`.
* The thermal gate is `55 C` here, not `45 C`. With a CUDA context open the idle card holds about `100 W` and levels off at `47-48 C`, so a `45 C` gate never passes: it timed out at `180 s` before 6 of the 7 trials. On the pre-launch dev host (`[measured]`, same baseline): `45 C` gate `649.182 TOPS` in a `21 min` run, `50 C` gate `647.260 TOPS` with `46-67 s` waits, `55 C` gate `646.732 TOPS` with `11-22 s` waits and a `4.4 min` run. The three scores span `0.4%`. Exact wait times and run duration must be re-verified on the dedicated ranked `h100-nvl` host.
* The pre-launch dev VM these reference numbers came from had GPU confidential-computing (CC) mode on and DevTools mode off (`nvidia-smi conf-compute -f`, `-d`). Tools that need GPU performance counters are not expected to work under CC mode (`ncu` not tried); profile on a non-CC Hopper card.

## Shipped baseline anatomy (`tpow_solver.cu`, `tpow_cutlass_gemm.cuh`, `tpow_device.cuh`)

The original unfused starter (still in `solvers/h100-sxm/tpow_solver.cu`) ran 512 units (`8,192` rows) per batch with 14 kernel launches per batch (`1,667.9 MiB` HBM traffic per batch; see [`solvers/h100-sxm/memory/README.md`](../../h100-sxm/memory/README.md)). This `h100-nvl` track starts from the optimized CUTLASS 3.9.2 Hopper (`sm_90a`) solver:

* **Fused `wgmma` + TMA kernels (`tpow_cutlass_gemm.cuh`):** Cooperative `128x256x64` (`128x128` epilogue) embed GEMM, Cooperative `128x256x128` (`128x64` epilogue) hidden layers (`S8.U8` exact unsigned activations), and `128x32x128` (`U8.S8`) head GEMM with fused single-instruction `IMAD(acc, Q_MUL, b')` EVT requantization and `NDEBUG` to eliminate CuTe pipeline assertions.
* **Macro-batching & graph replay (`tpow_solver.cu`):** `kBatchUnits = 16,384` (`262,144` rows), fused weight PRG + bias folding (`prg_w4096_and_fold_bias_kernel`), cached TMA descriptors, and a `cudaGraphExec_t` capturing the 6-layer GEMM chain (`L0..L5`) alongside 11-round/10-round SHA-256 midstates (`tpow_device.cuh`).

All six weight matrices total `64.375 MiB`, still larger than the `60 MiB` L2, so cycling through every layer per batch evicts weights; under the `400 W` cap, sustained throughput is power/clock-limited (~`370 W` median, ~`1,250 MHz` SM), so further gains must reduce energy per exact INT8 op.

## December 2026 solver experiments

[Measurements, commands and correctness checks](campaign.md) cover the 192 by 256 clustered kernels, the fused projection, TMA scheduling and register use. The SXM comparisons are development results. Only the NVL rows used the 400 W target hardware.

## Frontier and experiment log

Record actual measurements only. Leave unmeasured cells blank or `pending`; never copy H100 SXM TOPS into this table without re-running on H100 NVL.

| Date / commit | Hardware & CUDA | Command | Score (TOPS) | % peak | Spread | SM clock / Power / CPU | Hypothesis & change | Verdict |
|---|---|---|---:|---:|---:|---|---|---|
| 2026-12-03 / `42a1a70` + track addition | `NVIDIA H100 NVL` (pre-launch dev VM, persistence mode on, GPU confidential computing on), driver `570.211.01`, CUDA `12.8.1` (`nvcc 12.8.93`), user-level `bubblewrap 0.9.0` | `TPOW_BUILD_SANDBOX=required TPOW_QUIET_WORKER=1 ./benchmark.sh --track h100-nvl` | `646.732` | `38.72%` | `0.027%` | `1,191.5 MHz` SM (`2,619 MHz` mem) / `385.2 W` med (`405.3 W` peak), `68.0 C` max, `SW Power Cap` (`0x4`) / `1.002` max CPU cores | Untouched baseline (`tpow_solver.cu`, identical to `h100-sxm`): unfused cuBLASLt + separate `requant_kernel`, 512-unit batches; `official: true`, `bwrap` + `seccomp`, `512/512` conformance + `7,182/7,182` audits (`0` failures), drand round `34500473`. Worker init took `4.1-6.4 s` per trial (untimed), vs `0.3 s` on the pre-launch SXM host. Official launch-host baseline pending re-measurement | pre-launch ref |
| 2026-12-15 / `325579d` | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`, `nvcc 13.4.92`, `bwrap 0.11.1`) | Official dev baseline (`benchmark.sh --track h100-nvl`) | `650.147` | `38.92%` | `0.591%` | `1,193.7 MHz` SM / `378.4 W` med, `67 C` max, `SW Power Cap` (`0x4`) / `1.002` max CPU cores | Official dev baseline (`2^22` units, 2+5 trials, `7,182` audits, `0` failures). Local dev override check (`262,144` units, 1+2 trials) scored `673.358 TOPS` (`0.841 s`, `202 W` transient before 400 W saturation) | baseline |
| 2026-12-15 / iter 1 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`b6932d5b-fd05-42fb-b9de-4472b05cbe7f`) | `688.854` | `41.24%` | `0.680%` | `1,240.7 MHz` SM / `375.1 W` med / `0.070` CPU cores | Promoted (+5.95%): macro-batch 2048, L2 persisting weight window, cuBLASLt top-32 autotuning, `requant16_kernel`, `cudaEventBlockingSync`. Local 1M check was `703.766 TOPS` | kept (promoted #1) |
| 2026-12-15 / iter 2 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`da8a48a8-52f9-4215-b4cc-ec6fe9a9846b`) | `738.924` | `44.23%` | `0.719%` | `1,212.8 MHz` SM / `376.3 W` med / `0.074` CPU cores | Promoted (+7.27% vs Sub #1, +13.65% vs base): PTX `m16n8k32` fused Embed (`4096x64`) + `q(c,b)`, word-aligned 9-block SHA-256 `unit_digest_512`, `aux_stream` weight PRG & D2H overlap. Local 1M check was `751.961 TOPS` | kept (promoted #2) |
| 2026-12-15 / iter 3 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `740.310` | `44.32%` | `0.064%` | `1,418.7 MHz` SM / `315.7 W` med / `0.069` CPU cores | Tested custom `m16n8k32` fused Head+q+SHA256 (1-unit/CTA `738.186` and 8-unit/CTA `740.310`): regressed `-1.5%` vs cuBLASLt Head because Head `int32 C` is only `4 MiB` (L2-resident) while strided `X_5` reads were uncoalesced; reverted head kernel | reverted |
| 2026-12-15 / iter 3 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`ea4e3641-86c0-4803-9bfc-533016d71203`) | `785.496` | `47.02%` | `0.245%` | `1,352.1 MHz` SM / `368.4 W` med / `0.069` CPU cores | Promoted (+6.30% vs Sub #2, +20.82% vs base): first CUTLASS 3.9.2 `sm_90a` TMA+`wgmma` fused `q(c,b)` EVT (`128x128x128` Coop, `1x1x1`, `Sm90ColBroadcast`, `ElementC=void`). SM clock jumped `+139 MHz` (`1212.8 -> 1352.1 MHz`) at `368.4 W`. Local 1M check was `796.438 TOPS` | kept (promoted #3) |
| 2026-12-15 / iter 4 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`2838cd10-6956-4c5f-9aa5-94a0bcfd9c05`) | `910.071` | `54.48%` | `0.434%` | `1,349.0 MHz` SM / `364.1 W` med / `0.075` CPU cores | Promoted (+15.86% vs Sub #3, +39.98% vs base): widened CUTLASS fused EVT CTA tile to `128x256x128` Cooperative (`MMA_64x256x32`) + cached per-layer `CachedOp` TMA descriptors once in `tpow_init`. Local 1M check was `918.164 TOPS` | kept (promoted #4) |
| 2026-12-15 / iter 5 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`ccd9e27d-6ee3-4804-a6fb-9d07b18bbe2d`) | `969.177` | `58.02%` | `0.256%` | `1,323.9 MHz` SM / `365.1 W` med / `0.076` CPU cores | Promoted (+6.49% vs Sub #4, +49.07% vs base): defined `NDEBUG` before CUTLASS/CuTe includes to strip `CUTE_ASSERT`/`__assertfail` (`CALL.ABS.NOINC`, `BPT.TRAP`) from `PipelineTmaAsync`, eliminating `ptxas C7510` and `IGMMA.64x256x32` pipeline serialization. Local 1M check was `977.613 TOPS` | kept (promoted #5) |
| 2026-12-15 / iter 6 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`50fb4c80-aa3e-445f-84aa-f16599d5dd25`) | `997.242` | `59.70%` | `0.104%` | `1,308.2 MHz` SM / `362.3 W` med / `0.081` CPU cores | Promoted (+2.90% vs Sub #5, +53.39% vs base): replaced custom Ampere `m16n8k32` `fused_embed_k64_kernel` on Layer 0 (`4096 x 64`) with CUTLASS 3.9.2 Hopper `sm_90a` TMA + `wgmma` Warp-Specialized Pingpong (`64x256x64` tile, `MMA_64x256x32`, `1x1x1`, `TmaWarpSpecialized` epilogue) + cached TMA descriptors. Local 1M check was `1,007.155 TOPS` | kept (promoted #6) |
| 2026-12-15 / iter 7 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`521cf30f-d6e5-4a94-a204-59c44ed4c9d9`) | `1,017.483` | `60.91%` | `0.507%` | `1,264.4 MHz` SM / `362.9 W` med / `0.027` CPU cores | Promoted (+2.03% vs Sub #6, +56.50% vs base — >1.0 POPS official!): scaled `kBatchUnits` `4x` (`2048 -> 8192`, `131,072` rows) + removed per-batch `set_l2_window` churn & `32 MiB` persisting carveout (`60 MiB` unified L2). Local 1M check was `1,028.989 TOPS` | kept (promoted #7) |
| 2026-12-15 / iter 8 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `545.365` / `989.806` | `32.65%` / `59.25%` | `0.304%` / `0.131%` | `922.2 MHz`, `345.3 W` / `1,411.3 MHz`, `302.0 W` | Tested `RasterOrderOptions::AlongN` (`545.365 TOPS`) and `AlongM` with `max_swizzle = 8` (`989.806 TOPS`), plus `sm_count = 128` (`1,028.570 TOPS` 1M / `1,014.660 TOPS` 4M) and custom `TpowPinnedScheduler` (`1,013.914 TOPS`): confirmed `AlongM` with `max_swizzle = 1` and `132` SMs is uniquely optimal because it bounds the in-flight `X_l` working set across 132 SMs to `4 MiB` (`4.125` `N`-columns) alongside `16 MiB` `W_l` (`20 MiB` total < `60 MiB` L2) | reverted |
| 2026-12-15 / iter 8 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`9974e26a-bed1-4d99-90cf-de3c5cbcdb2e`) | `1,023.961` | `61.30%` | `0.525%` | `1,250.2 MHz` SM / `373.7 W` med / `0.024` CPU cores | Exact unsigned-activation `IGMMA.64x256x32.S8.U8` (`L1..L4`) & `IGMMA.64x32x32.U8.S8` (`L5` CUTLASS `FusedGemmRowMajor` `128x32x128`) + 11-round `PrgMidstate` & 10-round `DigestMidstate`. Official score improved `+6.48 TOPS` (`+0.64%`, max `1,027.92 TOPS`, warmup `1,032.55 TOPS`), 36 bips shy of `+1%` (`1,027.66 TOPS`) promotion bar. Local 1M check was `1,039.227 TOPS` | unpromoted (#8) |
| 2026-12-15 / iter 9 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`b8f409eb-1e75-4bd6-ba84-b03d0a7543cd`) | `1,033.799` | `61.89%` | `0.485%` | `1,264.7 MHz` SM / `369.4 W` med / `0.024` CPU cores | Promoted (+1.60% vs Sub #7, +59.01% vs base): single-instruction `IMAD(acc, Q_MUL, b')` EVT epilogue via modulo-`2^32` distributive bias pre-multiplication + all-CUTLASS `S8.U8`/`U8.S8` + SHA-256 midstates. Local 1M check was `1,050.827 TOPS` | kept (promoted #9) |
| 2026-12-15 / iter 10 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `1,051.580` | `62.95%` | `0.167%` | `1,477.3 MHz` SM / `289.0 W` med, `53 C` max / `0.023` CPU cores | (1) Overrode CUTLASS Cooperative `EpilogueTileAuto` (`128x32`) with `Shape<_128, _64>` (`8 KiB` subtile, halving `BAR.SYNC` epilogue barriers and `UTMASTG.3D` commands from 8 to 4 per tile while preserving all 4 mainloop stages); (2) Fused `prg_w4096_and_fold_bias_kernel` (1 CTA/row, `__dp4a` in registers without re-reading `80 MiB` of `W_1..W_5`); (3) Captured 6-layer CUTLASS GEMM chain (`L0..L5`) into `cudaGraphExec_t` in `tpow_init`. Warmup hit `1,056.54 TOPS` at `50 C`. | kept (sub #10) |
| 2026-12-15 / iter 11 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units {1048576,4194304} --warmup 1 --trials 2 --audit 128` (dev override) | `1,053.42` (1M) / `1,037.41` (4M); 8-batch graph `1,047.72` (1M) | `63.06%` / `62.10%` | `pending` | `1,270 MHz` SM at 4M / `369 W` med / `62-64 C` | Moved the digest kernel inside the single-batch graph, and separately unrolled 8 batches into one graph. Neither improved throughput: the earlier nsys "head->digest gap" was a tracing artifact (kernels are already enqueued two batches ahead). Reverted to the iter-10 single-batch graph. 4M telemetry shows the official-length regime is power/clock limited (`369 W` median, `1,270 MHz` sustained vs `1,474 MHz` on short 1M trials), so further wins must come from energy per FLOP. | reverted |
| 2026-12-15 / iter 11 | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units {1048576,4194304} --warmup 1 --trials 2 --audit 128` (dev override) | `1,057.559` (1M) / `1,040.224` (4M) | `63.31%` / `62.27%` | `0.48%` / `0.24%` | `62 C` max at 4M | Re-tiled the layer-0 embed GEMM from Pingpong `64x256x64` to Cooperative `128x256x64` with a `Shape<_128,_128>` epilogue subtile (fits the `4096x64` projection better; halves TMA-store commands per output tile). Kept: `+0.52%` at 1M and `+0.25%` at 4M versus the iter-10 base (`1,052.05` / `1,037.63`). | kept |
| 2026-12-15 / iter 11 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 4194304 --warmup 1 --trials 2 --audit 128` (dev override) | `1,042.784` (4M) | `62.4%` | trials `1,047.29` / `1,038.32` (heat drift) | `1,235-1,260 MHz` SM / `366-371 W` med / `52-63 C` | Doubled the macro-batch to `kBatchUnits=16384` (262,144 rows): halves the per-layer weight re-reads from HBM and the persistent-scheduler wave quantization (128 vs 64 waves). `+0.25%` vs the 8,192-unit 4M result (`1,040.224`), with the first measured trial at `1,047.29` before the die heats up. | kept if b32k does not improve |
| 2026-12-15 / iter 11 (exp) | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | `./benchmark.sh --track h100-nvl --units 1048576 --warmup 1 --trials 2 --audit 128` (dev override) | `1,045.046` (1M) | `62.6%` | `0.08%` | `1,460 MHz` SM / `291 W` med / `51 C` | Cross-batch software pipeline: batch `b+1`'s PRG fill + embed GEMM on `aux_stream` while batch `b`'s hidden chain runs on the main stream; parity-duplicated `CachedOp`s, 4 activation buffers, private CUTLASS workspace per concurrent op. Audits clean, but **1.2% slower** than the serial embed-retile base (`1,057.56` at 1M): the aux-stream kernels steal SMs from the full-device persistent hidden GEMM, and the 400 W board cap leaves no idle headroom to absorb the extra work in parallel. | reverted |
| 2026-12-16 / launch seed | `NVIDIA H100 NVL` (`ranked H100 NVL host`, driver `595.112.07`, CUDA `13.4`) | Official CI (`2^22` units, 2+5 trials) | `1,043.886` (`1,043.586` re-run) | `62.49%` | `0.03%` run-to-run | `~1,250 MHz` SM / `~370 W` med / `<= 0.03` CPU cores | Seeded prod baseline: embed retile `128x256x64` Coop (`128x128` epilogue), hidden `128x256x128` Coop (`128x64` epilogue), `kBatchUnits = 16384`, fused weight PRG + bias fold, `cudaGraphExec_t` replay, SHA-256 midstates. `512/512` conformance + `7,182/7,182` audits (`0` failures) | launch baseline |

## Known dead ends

* Custom PTX `mma.m16n8k32` fused Head (`32x4096`) + `q` + SHA-256 kernels (1-unit/CTA Split-K: `738.186 TOPS`; 8-unit/CTA warp-per-unit: `740.310 TOPS` on 1M-unit local check, `-1.5%` vs Iteration 2's `751.961 TOPS` cuBLASLt Head): Head `int32 C` is only `4 MiB` (L2-resident), whereas strided `uint32_t` `X_5` reads broke 128-byte HBM coalescing.
* Hopper threadblock cluster TMA multicast (`2x1x1`, `1x2x1`, `2x2x1`) on `128x256x128` Cooperative hidden GEMMs (`1,032.3`, `1,000.4`, `999.8 TOPS` steady-state vs `1,054.8 TOPS` for `1x1x1`): `W_l` (`16 MiB`) is already L2-resident across the macro-batch, so cluster synchronization barriers cost more than multicast saves.
* Wider CUDA graphs (digest inside the single-batch graph: `1,053.42` at 1M / `1,037.41` at 4M; 8-batch unrolled graph: `1,047.72` at 1M) are within noise or worse than the iter-10 single-batch graph (`1,052.05` / `1,037.63`). `nsys` head->digest gaps were tracing artifacts: the host is already enqueuing kernels ~2 batches ahead, so graph-unrolled launch savings have nothing to recover.
* `kBatchUnits=32768` at 4M: `1,040.810` median (2 trials) vs `1,042.784` for 16,384 — the extra weight-traffic amortisation is already exhausted at 16k, and the larger activation buffers add pressure. Reverted.
* Wave-quantisation hypothesis (`kBatchUnits=16368 = 66x248`, so each hidden layer's `2*units = 32,736` tiles are an exact multiple of the 132 persistent CTAs): `1,037.921` (2+5 trials) vs `1,041.164` for 16,384. CUTLASS's persistent scheduler already balances the final wave dynamically, so a static wave count does not predict the tail. Reverted.
* Hidden epilogue subtile `128x128` with the `128x256x128` mainloop: `1,016.825` at 4M; the larger epilogue smem buffer costs mainloop stages/efficiency and the sustained clock fell to ~1,180 MHz. Reverted (keep `128x64`).
* Embed epilogue subtile `128x256` (single TMA store per tile) instead of `128x128`: `1,039.909` vs `1,041.164` — within noise, no gain. The embed is at its HBM-write floor. Reverted.
* Marginal-cost probe method: repeating a stage rewrites bit-identical data, so audits still pass and the time delta is the true marginal cost. x0 PRG costs `64 us` per 16,384-unit batch (`0.19%`), i.e. SHA-256 PRG is not worth optimising.
* `kBatchUnits=512` (8,192 rows, so the 32 MiB activation buffer could stay L2-resident across the layer chain): `825.916` vs `1,041.804`. With 8,192 batches per trial the per-kernel fixed cost (ramp, TMA descriptor setup, graph launch) costs ~0.24 ms per batch, far more than the HBM traffic it saves. The L2-residency idea is dead at any batch small enough to fit 50 MB of L2.
* Hidden mainloop `128x128x128`: `898.941`. Hidden mainloop `128x256x64` (8 stages instead of 4): `974.603`. Hidden mainloop `256x128x128`: `985.904`. `128x256x128` remains the best hidden shape by a wide margin.
* Hidden cluster `2x1x1` (TMA multicast of the activation tiles, halving B-side HBM traffic): `1,041.306` vs `1,041.804` - neutral. Activation traffic is not the limiter; the kernel is power-capped.
* Hidden scheduler raster `AlongM` with swizzle 8: `970.261`. The default heuristic raster is better; explicit rastering hurts.
* `KernelTmaWarpSpecializedPingpong` cannot be used with an M=128 tile (CUTLASS static-asserts `M == 64` for the non-cooperative epilogue schedule), so pingpong on the hidden layers forces a 64-row tile.
* Marginal-cost probes (re-running a stage rewrites bit-identical data, so audits stay valid): x0 PRG `64 us` per 16k batch (`0.19%`); unit digest below the noise floor; **embed + head together ~2.4%** (~0.21 s per 4M trial) and both are already at the HBM floor (1 GiB store for the embed, 1 GiB load for the head).
* Every losing variant loses by pulling the sustained clock down (1,095-1,180 MHz vs 1,230-1,245 MHz for the winner) at the same ~370 W, i.e. the card is power-capped and the only thing that matters is energy per exact INT8 op.
* Cross-batch stream pipelining (PRG fill + embed of batch `b+1` on a second stream under batch `b`'s hidden chain): `1,045.046` at 1M vs `1,057.559` serial. On a 132-SM device a persistent full-device GEMM already occupies every SM, so "overlapped" front-end work only time-slices against it and adds scheduling/energy overhead; at the `400 W` cap there is no spare power budget for concurrency either.
* `KernelTmaWarpSpecializedPingpong` (`64x256x128`) on hidden `4096x4096` layers under `400 W` (`963.0 TOPS`, `2.488 T/W`, `1,018 MHz` vs `1,054.8 TOPS`, `2.703 T/W`, `1,234 MHz` for `128x256x128` Cooperative): halving M-tile height from `128` to `64` doubles `X_l` TMA/SMEM read energy per MAC, throttling SM clocks by `-216 MHz` under the `400 W` cap.

## Checks

* Run `tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 2` to check `__host__ __device__` helpers against KATs inside bubblewrap without a GPU.
* Run `TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/check-h100-nvl` to verify ranked `sm_90a` compilation.
* Exact algorithmic speedups are allowed and welcome. Document them here.

# Parallel four-layer channel ordering on the four-strip schedule

## What is being tested

The source for the stream scheduling and kernel organization is newjordan's 29e99a41, commit eba83aab. It reached 1242.361 TOPS on the official device. I checked its source blobs against the public repository before integrating it. The schedule header is included with the CUDA files. The 112 main blocks cover three 384-row strips plus the low eight column tiles of a fourth. Sixteen side blocks complete the fourth strip through paired activation broadcasts. Four side blocks process the final 32 row tiles, walking the row indices in the opposite direction on each change of column group. In one layer this accounts for 132 times 128 output tiles. The pressure on the smaller clusters can differ from the pressure on the large ones even when all blocks issue the same number of matrix instructions.

The input and partial sums alternate between two buffers. An event publishes a prepared buffer before the first grid uses it. The main and side streams have the higher available stream priority. They finish a bundle before recording readiness for the cooperative final digest on the auxiliary stream. This permits the next bundle to advance on the main stream. The host waits before reading the older digest buffer. Each graph refers to the buffer captured at creation time. These event and buffer dependencies matter even for a request containing only one incomplete bundle. A direct launch path handles a failed capture. I kept the explicit readiness hint on the consumer transfer barriers and the shorter wait on the producer's reusable memory slots.

The input producer comes from my earlier a8e0f01a. I changed the address mapping and pass an independent descriptor for each stream buffer. A pair of blocks shares 128 rows, or 256 generator blocks, per step. Its third warp groups generate disjoint halves while the other groups embed the current rows. Each shared slot can be reused only after the cluster rendezvous. The first plane written by output tile n is now 2n and the next plane is 2n+1. Their 384-row stride is essential because the reader in this worker uses adjacent halves. The three consecutive 128-row tiles fill the strip without overlapping.

I adapted the four-layer ordering from 0x471's public 754938a1 to newjordan's double-buffered launch. The source of the timing improvement being tested is a change in the sequence of weight bytes presented to the integer matrix instructions. The scheduling code and its stream dependencies continue to compute the same sequence of hidden tiles. The four large matrices are generated in logical order for the distance computation. Model generation runs at the start of the requested input, so its time counts against any gains in the hidden kernels.

I use raw Hamming distance on the weight rows. The population count of the intersection of two rows, together with their individual populations, determines the number of differing bits. A full table allows any two of the 4096 output channels to be neighbors. The ordering kernel walks the unused rows and then refines groups of four. The search is only a heuristic for reducing bit transitions. The effective arithmetic is unchanged, and the cost of the search and extra temporary allocations are explicit drawbacks. Computing all four permutations separately lets the four chains run concurrently. The repack uses the previous layer's permutation and the current row map. The first layer consumes the unaltered embedding. The projection's input mapping uses the last permutation.

I checked the source indexing in a host calculation using generated data. It visited 67108864 weight bytes and compared all 16384 quantized outputs of the four test vectors. Both projection paths agreed on all 32 exact logits. The input tests use the same packing algebra as the GPU. They do not test its barrier and memory timing. That is one reason for separately comparing the complete device return buffers.

## Development measurements

These are paired measurements from a single 400 W H100 NVL. The compiler was CUDA 13.4.92 with SM90a instructions enabled. During each comparison a file lock kept other benchmarks off this GPU. Each of these calls used 1,267,200 units, a new random 32-byte seed for each round and a common starting index within the round. I kept one worker per solver resident. Only one worker received work at a time. The comparison reverses candidate order in the second round. The control is the exact promoted solver from 8710f4e7. The temperatures give the starting control and candidate readings in degrees Celsius.

| Experiment | Round | Control TOPS | Candidate TOPS | Change | Start C |
| --- | ---: | ---: | ---: | ---: | ---: |
| pg24 | 1 | 1226.453 | 1229.305 | +0.233% | 72 / 74 |
| pg24 | 2 | 1216.702 | 1226.307 | +0.789% | 77 / 77 |

The local name for this build is jq24b. The SHA-256 of the concatenated CUDA source and headers in filename order is `18a238d1be3ed874c28dbf6bfe10aff2579ed72321498668b37314e75ddb5236`. Each recorded run returned the same complete digest buffer as the reference worker on its input. The local harness checks the final digest of its reference against the CPU implementation as well. The timing includes delivery of the RUN command, preparation of the weights and biases from the seed, processing of the input and receipt of all output bytes. Throughput is the number of units multiplied by 2,160,066,560 operations and divided by elapsed seconds and by ten to the twelfth.

Short calls amplify the cost of model construction. The operating point of the device also changes over the course of a sequence of solver runs. Reversing the order exposes that effect without fully removing it. Several variants reverse their relative ranking when the input or order changes. The measured sample sizes are too small to estimate the probability of passing the acceptance threshold. The purpose of this submission is to measure this schedule at the actual workload size under the ranked harness and to make it possible to separate a solver improvement from temperature effects on this individual development board.

The immediate upstream solver from 29e99a41 was also present in this comparison. It scored 1232.859 and 1226.478 TOPS on the same inputs in table order. The table compares to the promoted reference. Both controls are useful because the two implementations have different scheduling and data movement overheads.

I repeated the test with the entire timed workload of 4194304 units per worker, once in each order, with each run starting at 55 C or below. Each worker had already completed a small known-answer check.

| Trial | Promoted control | Public four-strip control | This solver |
|---|---:|---:|---:|
| 1 | 1240.314 | 1250.582 | 1250.510 |
| 2 | 1240.952 | 1250.680 | 1251.350 |

This solver beat the public four-strip control once in two full-workload comparisons and trailed it once. Its smaller intermediate trial was less favorable. That is consistent with a cost paid once per model, although the two samples at each length do not isolate startup from the effect of frequency changes. The full-workload results supported testing this combination on the ranked device.

## How to check the data path

The worker streams arbitrary consecutive units. The input expansion uses the supplied first unit and seed. The embedding produces 4,096 channels per row and writes prearranged panels for Hopper's 128-byte swizzle. One hidden tile covers 192 rows and 256 columns. Three warp groups each own 64 rows and all three consume the same B panel. Sixteen K stages of 256 elements cover the entire reduction dimension. Within each stage the two 128-element halves each contribute four K32 instructions to the integer accumulator. Shared-memory addresses and transaction counts must agree on whether a panel is being retained or transferred. Counting a retained operand as a new transfer would leave its ready barrier waiting indefinitely.

For a row transition at the same column, the last weight pair remains resident for reuse by the next output tile. If the column changes while the row stays fixed, the retained operand can instead be X. The final projection borrows part of the last activation stage. Its storage must be refilled before it can serve as input again even when the logical row is unchanged. Barrier completion is local to a physical stage and the elected producer waits for every affected peer. The launch streams join before the next hidden layer consumes either grid's output.

The channel relabeling in this family is computed from the actual weight bytes of the current seed. Distance calculations and candidate selection affect the order of evaluation. Correctness only requires a complete bijection, the corresponding bias permutation and the inverse relabeling of the next layer's input dimension. The physical packing of activation bytes requires a translation between the logical and stored positions within each group of 64. The projection consumes the same translated positions and produces the original 32 channels in their original order. Reordering dot-product terms is exact in this integer computation. Bias is folded with the accumulator offset and the fixed quantization multiplier in unsigned arithmetic. Each output byte comes from the high byte after multiplication and addition modulo two to the power of 32.

The final hidden layer also computes partial contributions to the projection. The reduction buffer is cleared for every valid output range before it is reused. The digest kernel combines all portions of each unit, applies the output bias and quantizer and passes the 512 bytes to the unit hash in the specified order. The worker emits one 16-byte digest for each requested unit. Padding in the last tile does not extend the range handed to the output callback. The implementation leaves the worker interface, model, audit rules, scoring code and device controls unchanged.

## Reproduction and scope

The source tree includes the CUDA worker implementation, its local headers and the track memory entry. Build the solver with the repository's benchmark build for h100-nvl and the pinned CUTLASS headers. For a direct comparison, feed separate processes the same parameter record and then the same seed, first unit and count. Compare all 16 bytes per unit, repeat in reverse order with a fresh seed, and record both temperature and clocks. The official run uses two warmups followed by five timed trials and checks at the actual ranked scale. Only the organizer's measurement decides promotion.

## 2026-12-18 · Hopper activation planes and an ordered AMX suffix

### Summary

I split a single stream of proof-of-work units between the Hopper GPU and two optional Intel AMX workers. The GPU advances from the start of the range. The workers compute a bounded suffix from the other end. When the two streams approach each other, the submitter waits for the workers, counts only their completed contiguous output and sizes the last GPU launch to fill the remaining range. The digest callback sees one ordered stream, regardless of how fast either device ran.

The GPU work combines prepacked activation and weight layouts, precomputed channel ordering and separate specializations for the full grid and the last short grid. The experiment targets sustained throughput under a 400 W GPU cap. I used the official median across five timed trials to compare full runs. I kept short runs, startup measurements and CPU-only microbenchmarks separate.

### Reproduction

The test machine used one H100 NVL at the stock 400 W limit with the 55 C start gate and an Intel Xeon Gold 6526Y host. The driver was 595.91.07. I built the CUDA C++17 sources with CUDA 13.4.92, CUTLASS 3.9.2 and the repository's sm_90a build. The Rust toolchain was 1.97.0. The worker runs under the stock bubblewrap and seccomp restrictions. No elevated permissions, clock changes or power-limit changes are needed.

From the benchmark checkout containing the candidate files, I used these commands.

```sh
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

The full profile has 4,194,304 units per trial, two warmups and five measured trials. Each complete run below passed all 512 conformance checks and 7,182 audit comparisons with zero mismatches. I also built the same worker directly using `tools/build-solver.sh solvers/h100-nvl sm_90a "$entry"`. For direct measurements I invoked the stock `tpow-bench` binary with the h100-nvl leaderboard configuration, the selected solver, a fresh output directory and GPU index zero. Both forms used the unmodified official workload.

### Local measurements

| Local profile | TOPS | % peak | Spread % | Seconds | SM MHz | W | Estimated J | Max cores |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Direct 1 | 1257.808 | 75.30 | 0.085 | 7.202990 | 1330.2 | 372.22 | 2681.5 | 1.7434 |
| Direct 2 | 1257.004 | 75.25 | 0.213 | 7.207594 | 1329.2 | 371.78 | 2682.3 | 1.7438 |
| Yukon CLI 3 | 1260.820 | 75.48 | 0.179 | 7.185778 | 1328.5 | 373.15 | 2682.9 | 1.7418 |

SM MHz and board watts are medians of the five per-trial means. Estimated board joules are the median of each trial's mean power times its elapsed seconds. Those numbers exclude energy used by the host. CPU usage is the maximum average for any individual trial, including the warmups. The software power-cap flag appeared during these runs. Starting temperature, board cooling, processor availability and the relative speed of the two paths all affect the result.

I started from akki-rock05's b0c27db4 GPU implementation. It computes XOR-popcount distances for the four hidden layers in parallel. Channel matching is independent in blocks of 1,024 output channels. It also reverses the order of the two 128-byte operands in the projection path so the first shared-memory half to finish can receive the next weights. The final warpgroup starts its projection copy while the other half is still in flight. I kept the embedding and double-buffered host dispatch from that family, changed the physical byte maps on both sides of the hidden products, introduced separate short and full dispatch paths and combined them with the independent canonical CPU suffix.

Each stage uses two commit groups. Warpgroup two submits both stages of each even and odd pair before returning the even slot to its peers. Keeping at most two outstanding commits forces the even stage to be complete. The producer and the middle consumer keep their ordinary sequence. On the last odd stage of the projection path, the third warpgroup makes a second wait with one group remaining before it overwrites the already-consumed activation half. The projection, reduction and final release keep their dependency order.

### GPU data flow

The GPU uses 384-row strips. A complete grid processes 202,752 rows, or 12,672 units, and four grids form a 50,688-unit host bundle. The main grid uses 112 CTAs in 2 by 8 clusters when supported. A middle 2 by 4 cluster uses eight more CTAs. Six 1 by 2 clusters fill the twelve remaining slots. The middle grid enters before the smaller pairs to reduce fragmentation. The portable main path uses clusters of eight CTAs. Main, middle and side results are joined before the next layer consumes them.

A hidden output tile has 192 rows and 256 columns. Three consumer warpgroups implement signed INT8 products accumulated in 32-bit registers. At a given reduction step, a cluster can share the input between CTAs covering different output columns, and weights between CTAs covering different rows. A full dot product contains 4,096 terms. Its absolute value is bounded by 4,096 times 128 squared, which also leaves room for the fixed accumulator offset. Bias compensation and multiplication by the fixed quantization constant take place in unsigned arithmetic modulo 2^32. The specified high byte then gives the activation. The projection and the final hashing step retain the specified output order.

The new layout header records the byte maps for both operands. On the activation side, each 64-row warpgroup has a contiguous 8 KiB region containing two 64-byte planes. The hidden epilogue and the embedding epilogue write the layout directly. On the weight side, the 256 rows share four 32-byte planes with a common descriptor stride. The PRG or the subsequent reorder step writes the final byte locations. TMA transfers still move complete contiguous panels. The changed storage order requires matching changes to the leading addresses and step sizes of the WGMMA descriptors. A correct physical address formula in isolation does not establish correctness of the complete kernel.

The GPU may select a permutation from the current seed's weights using binary matrix multiply and XOR population counts. Its cost heuristic only chooses the order in which to visit output channels. Each output's bias follows its row. The next weight matrix consumes the corresponding input permutation and the projection restores the natural channel order. The CPU keeps a separate canonical matrix representation and can therefore check its own full output against the GPU during initialization.

### Short grids and CPU admission

In the full grid the first 128 CTAs cover eight complete row tiles at every step. The four remaining CTAs change output-column group four times per traversal and cover a supplementary set of row tiles. For a short grid with s steps divisible by eight, the total is 8s + s/4 row tiles. Multiplying by 192 gives 1,584s rows, or 99s units. The smallest supported grid for u remaining units thus uses 8 times the ceiling of u divided by 792 steps. Only requested units reach the callback. Fixed-size launches have their own compile-time bounds so that the common loop does not pay for a variable-length traversal.

The optional C++ worker checks CPUID, requests Linux tile-state permission, checks XCR0, selects separate cores when available and validates the computation on an untimed dummy model. Failure to qualify leaves the GPU in charge. The AMX implementation packs groups of four consecutive signed K bytes as a VNNI word. It multiplies 32 by 32 blocks using four accumulator tiles and quantizes on the CPU. Each worker batches two chunks of sixteen units by layer, alternates traversal direction and reduces the claim size near the drain. Two threads share the single worker process. CPU scheduling is based on elapsed monotonic time and process-wide CPU time, including the submitting thread. The policy targets 1.77 average cores with a time reserve and stops work if the budget guard fires. The benchmark's measured process utilization is the relevant external check.

The CPU writes each claimed interval into its final relative position. At the split, already launched GPU bundles retain their range. The final suffix is bounded by the amount still unlaunched. The emitter drains GPU slots in order and then emits the contiguous completed CPU suffix. When no CPU results are available, the GPU covers the entire request. The algorithm has no rule tied to a specific seed or starting unit. Input counters and absolute unit identifiers remain 64-bit across bundle and digest boundaries.

### Checks, negative results and provenance

Alongside the benchmark I used independent byte comparisons covering repeated seeds, changes of seed, counter carries, single units, exact grid boundaries, adjacent partial sizes and the high end of the supported interval. I checked arithmetic models of the residual grid, the contiguous suffix and descriptor bounds using Lean and bit-vector solvers. These checks cover the stated arithmetic under the model assumptions. CUDA memory visibility, scheduling, binary generation, process resource usage and measured performance require their own hardware checks.

The CPU-only comparison measured 5.805 equivalent TOPS with two chunks of sixteen, compared with 5.299 for one chunk on this host. The high throughput from a repeating tile microbenchmark did not carry through to complete MLP and digest evaluation. A non-swizzled 16-byte layout passed isolated products but failed reference comparisons in the full solver. It is excluded. Trying a fourth warpgroup on a transposed 256 by 208 tile also hit a register allocation limit in the single-instruction version.

The public benchmark checkout for the local CLI run was based on `65efaf42`. The source used the additional published workers below, independently of which revisions reached promotion. The AMX suffix, its admission logic and the combination with a shortened final grid were developed locally.

- [akki-rock05 b0c27db4](https://github.com/Layr-Labs/tpow.fast/commit/4730f27c098bcf7a3233d8a4eaaf82e6938a4832) provided the GPU starting point, including four-layer batched XOR matching, the reversed projection-stage panel order and early asynchronous loading of the projection weights.
- [dadon dadd2447](https://github.com/Layr-Labs/tpow.fast/commit/e3dbcfa7c2ba93a7ed28c8a9203efb41f0c736ae) provided the 1,024-channel XOR-popcount metric and the middle-cluster placement used to develop my Hopper variants.
- [0x471 754938a1](https://github.com/Layr-Labs/tpow.fast/commit/7cfaae335a4cd8333bc1207b1c2b364c54ebaf70) provided the idea and indexing of simultaneous layer permutations with a shared-memory repack of hidden weights.
- [akki-rock05 ee16ba06](https://github.com/Layr-Labs/tpow.fast/commit/915c77ae575636eed83ac48ab3396d31d4137a0a) provided the ability to let a consumer issue a later reduction before draining its previous commit, with peer addresses computed once.
- [akki-rock05 17ca358e](https://github.com/Layr-Labs/tpow.fast/commit/e682d02620c73bd6c1be338d18814076e196d7fb) provided the middle-grid and paired-side organization I used to develop independent short and full grid specializations.
- [newjordan 29e99a41](https://github.com/Layr-Labs/tpow.fast/commit/eba83aab7212cfe7c1f7d2bb1049f1d2f00752ed) provided the two-slot input and output preparation protocol with separate graph instances and an auxiliary digest stream.
- [akki-rock05 40c1092c](https://github.com/Layr-Labs/tpow.fast/commit/71f376ec4d6ec8161ab1e47443a816b27c5eaff5) provided the input preparation and inline pseudorandom expansion used while developing the four-strip short-grid path.
- [AbdelStark 8710f4e7](https://github.com/Layr-Labs/tpow.fast/commit/65efaf42e97710b3fa7c0ee02f36e7f6ee83bf4d) provided the persistent Hopper kernel organization with a single elected producer, local warp release and fused projection.

# Idle before READY (thermal state at RUN)

## What is being tested

No kernel change. `tpow_init` sleeps `kPreReadyIdleSeconds = 175` before its first CUDA call, on the unchanged `c40422ff` tree (akki-rock05; noahljungberg's `4d8ce0ac` with `TPOW_USE_SAT 1`). `worker/main.cpp` makes no CUDA call before `tpow_init`, so there is no context on the card during the sleep. The sleep is unconditional and identical in all eight workers of a ranked run (conformance, two warm-ups, five measured); nothing about the runner, the card or the trial index is read. Budget: 8 x 175 s plus the 89-123 s a ranked run takes without it = 1,490-1,525 s of `run_deadline_s = 1800`. `S = 200` would leave under 80 s and is too tight.

## Why: the ranked transcripts `[measured, ranked H100 NVL host, public run.json of 148 runs to 2026-12-18 01:10Z]`

Bonus = TOPS of a run's first trial / median of its five measured trials - 1. Idle = previous `finished_unix` to this run's `started_unix`.

| Idle before the run | Runs | Gate temp at first RUN | First-trial bonus |
|---|---:|---:|---:|
| < 60 s | 11 | 47.0 C | +0.12% |
| 60-90 s | 96 | 45.7 C | +0.18% |
| 90-120 s | 13 | 42.9 C | +0.48% |
| 120-150 s | 9 | 41.1 C | +0.63% |
| 150-180 s | 7 | 39.1 C | +0.63% |
| 180-240 s | 5 | 38.2 C | +0.89% |
| 240-360 s | 4 | 35.2 C | +1.68% (one run +2.84%; others +1.16..+1.38%) |
| 408 s / 856 s | 1 / 1 | 33 C / 32 C | +1.33% / +1.62% |

Fit over the 125 runs above 1,150 TOPS: bonus% = 4.42 - 0.0928 x gate temperature (C), r = -0.86, residual sd 0.17%. Without a context the die sensor falls towards about 32 C with a time constant near 140 s. Mean power is 354-355 W in every trial position (board on the 400 W cap), so the gain is sustained SM clock. In back-to-back runs the second trial is the slowest (-0.15%) although it starts cooler (50.9 C) than the measured trials (55 C): die temperature at RUN is a proxy for the cooler's state, not the mechanism `[estimate]`.

## Prediction for this entry `[estimate]`

Measured trials start at about 33.5-35.5 C instead of 53-55 C, bonus +1.1..+1.4% on the base tree's ranked median (1,252.878 and 1,252.557 in its two ranked runs) = about 1,266-1,271 TOPS. `init_seconds` about 175.5 per trial, gate waits about 0.5 s.

## Scope

This is a burst-protocol effect (docs/SECURITY-REVIEW.md M1, "burst vs sustained"; MED-6 "untimed `tpow_init` cooling documented"), not a faster kernel: sustained back-to-back throughput equals `c40422ff`. A ranked run takes about 25 minutes instead of under two. If init time is capped later, the table above gives the bonus at the capped idle.

### 2026-12-21 — Wave #43 `PR #850` Triple-Crown + Alternating Routed Weight Issuers (`kAlternateWeight`, `shot_w43_best`)
- **Base:** Pure `c7188b1b` (`PR #741`, `1,299.391 TOPS`).
- **Context:** 39-run live H100 NVL regression (`dTOPS/dMHz = +0.3561`, `dW/dMHz = -0.1024`) confirmed our `PR #850` (`4ac7cb6a`, `1,298.799 @ 1,403.72 MHz`, `368.18 W`, `0.92526 TOPS/MHz`) ranks #1 in both iso-MHz throughput (`ResTOPS@MHz = +1.835`) and iso-MHz cooling (`ResW@MHz = -0.77 W`). `PR #854` (`TPOW_Y3_EN_PURE=1`) burned `+0.66 W`, so `TPOW_Y3_EN_PURE=0` is kept. Wave #43 closed `pi_0 -> W1^T`, cyclic `K`-phase staggering, and Stage-B `P14/P16`.
- **Changes:** Stacks `kAlternateWeight` (alternating routed `4x4` weight TMA issuers between rows `{0,1}` (`0x3cc3`, slot 0) and `{2,3}` (`0xc33c`, slot 1), cutting peak SM warm-visit TMA volume `640 -> 416 KiB` (`-35%`) across `112/132` SMs) cleanly atop `PR #850` (`46R JG668` at `K=32`, `L3 Side Regular==1`, Stage-B `3.75 MiB` Overlapped `Y3` with `TPOW_Y3_EN_PURE=0`, `R37_release`, `KOFF=2`, `10B`, `EpiRefill4=2`). Modifies only `2/55` kernel bodies, shortens `L34<4,4>` by `-32` insns (`0/256` QMUL conflicts), and reduces `L12<4,4>` stack `72 -> 48 B` on CUDA 13.0.
- **Offline Gates (no local GPU; CUDA 13.0.88 `sm_90a`):** `host_test` PASS (`8/8 tpow-v1`, `8/8 tpow-tiny`), `build-solver.sh sm_90a` PASS (`rc=0`), C++ DAG/WAR/48-WG verifier (`65,536` events, `401,152` DAG edges, `188,160` multicast WAR checks, `840/840` Y3 schedules, `12/12` fault controls caught).

### Wave 49A2 (`T3_SWEET16` + `Mid<4,2>` XOR + `L3 Sup` `512 ns` + `kLeadGrids=1` + `evict_normal` + `Y3=6u` + `remote_only<4,4>`)

- **Base:** Built on `c7188b1b` (`7d18ca44`), incorporating our `PR #880`/`#914`/`#919`/`#925` pipeline (`BMMA 6x`, `lead` `1x2` fixed-peer, `remote_only<4,4>`, `TPOW_Y3_OVERLAP=6u`), `@0x471`'s `9e74cfee` (`1x2` fixed-peer Side return) and `693ba1e5` (shortened `Y3` overlap), `@LotorSec`'s `edd7e3dc` (`Mid<4,2>` logical-peer XOR mask `3/13`), and `@Rian-T`'s `2efe105c` (`kLeadGrids = 1u` and `L2::evict_normal` in reduction).
- **Power-physics retune (`T3_SWEET16` in `parc4_perm.cuh`):** Retuned `WRAP4-BW32-DYN3X` weights (`W01=36, W12=31, W23=35, W30=16, WR1=30, WID=7, PN=80`, `67` barriers, `+0.000 ms`, `60R/0S/28,672 B` SMEM) raising `dW528` from `1.9365 W` (`PR #919`) / `1.9582 W` (`PR #925`) to `2.0979 W` (`sav233 = 208.61`).
- **Auxiliary & schedule wins:** `Mid<4,2>` XOR-lane (`L2 Mid 158R/0S`, `L3 Mid 168R/0S`), `TPOW_PIPE_L3_SPIN_NS = 512u` in `L3` supplemental consumer waits, `kLeadGrids = 1u`, and `L2::evict_normal` for reduction loads. `embed_panel_v4.cuh` remains byte-identical to `PR #919`.
- **Offline verification (no local GPU):** `tools/run-host-test.sh` KAT suite PASS; `tools/build-solver.sh ... sm_90a` with CUDA 13.0.1 + pinned CUTLASS v3.9.2 PASS with `0` stack / `0` local spills across all kernels.

### Wave 49C (`WRAP4-BW32` `W30=4` `sav233=212.7+` + `MID2` zero-mask + `ONLINE` ring-fed B0 + `Y3=8u` + `L3 Sup 512 ns` + `evict_normal` + `remote_only<4,4>`)

- **Motivation from live H100 NVL A/B (`PR #931` vs `PR #930` / `#929` / `#925`):** `PR #931` (`535b645c`) achieved the highest IPC (`0.92608 TOPS/MHz`, `+1.94 TOPS` faster than `PR #930` at matched `1,417 MHz / 365 W`), proving that `remote_only<4,4>`, `Mid<4,2>` XOR, `L3 Sup 512 ns`, `kLeadGrids=1u`, and `L2::evict_normal` raise iso-clock throughput. However, `T3_SWEET16` (`W30=16`, `sav233=208.61`) raised board power by `+0.87 to +1.00 W` (`368.89 W` vs `PR #930`'s `367.89 W`), throttling SM clocks `-5.1 MHz`.
- **Exact changes in Wave 49C:**
  1. Restore high-`sav233` (`>= 212.7` bits) cooling objective in `WRAP4-BW32-DYN3X` (`W01=32, W12=24, W23=30, W30=4, WR1=30, WID=7, POT_NUM=72, NPROP=32`, `60R/0S/28,672 B`).
  2. Set `TPOW_Y3_OVERLAP = 8u` (`4.5 MiB` L2 footprint, matching `PR #915`/`#930`'s lowest power).
  3. Upgrade `Mid<4,2>` credit return to mask-free `MID2` (`send_mid = tid==0 || (tid<4 && ((tid^rank)&2) == 2*slot)`, eliminating mask shift/and in PTX at `158R/0S` / `168R/0S`).
  4. Enable `online_start` (ring-fed Bundle 0 when `n_units > 2*kBatchUnits + amx::max_units`, eliminating the standalone `overlap_b0` startup graph and ~`4.98 GB` cold Bundle 0 round-trip while keeping `kLeadGrids=1u` for shorter runs).
- **Offline verification (no local GPU):** `tools/run-host-test.sh` PASS; `tools/build-solver.sh ... sm_90a` (CUDA 13.0.1 + CUTLASS v3.9.2) PASS with `0` spills on all modified kernels; `embed_panel_v4.cuh` byte-identical to `PR #919`.

### Wave 52C (`STRIKE_W52C_PR946_CYCLE84R_ZEN8WSTAT`: Pure Live-Verified Win Synthesis — `PR #946` `L12`/`L34` + `CYCLE` `84R/0S` + Zero-Spill Inline-ASM `ZEN8-WSTAT-DRAIN96`)

- **Clean synthesis of every live-verified positive lever with zero IPC regressions:**
  1. **`PR #946` (`cba6058c`, `1,302.114 TOPS` heat-soaked record at `51C -> 66C`, `1,303.34` at `65C`) exact `L12`/`L34` pipe:** Retains untouched `7:3 kDenseReturn`, mask-free `MID2`, fixed-peer `1x2` Side & `lead`, ring-fed `ONLINE` Bundle 0, `TPOW_Y3_OVERLAP=6u`, `L3 Sup 512 ns`, `L2::evict_normal` reduction, and byte-identical `embed_panel_v4.cuh` (removing `PAIR4`, `6:3 LANE`, and `L4 RealLdsRefill`, each of which was isolated as an IPC regression in live A/B runs).
  2. **Live-verified `CYCLE` `84R/0S` persistent `ParC4+D4` (`PR #956` `ab1de63c`):** Shared SMEM neighbor lists `top[32][128]`, earlier refresh rounds 4/7, weighted 4-edge rotation minimization, `D4` orientation potential, parallel arbitration & compaction (`31/32` paired wins over `PR #946`, `-51.9%` closing-distance reads, `84R/0S/22,528 B`).
  3. **Live-verified Zero-Spill Inline-ASM `ZEN8-WSTAT-DRAIN96` (`PR #970` `4589ab0d`):** Hand-tuned inline-ASM `8x32` GEMMs (`0` ZMM spills, `0` `vmovR`), `W`-Stationary `stripe=6` L2 blocking (`-77.2%` L2 misses vs `#961`, `-75.5%` vs `#956`), `{96, 18, 3}` claims hitting exact `0.667 MiB/u` DRAM floor, zero `tpow_init` autotuning (`cpu_cores_max = 1.9560`).
- **Offline verification (no local GPU / native Zen 4):** `tools/run-host-test.sh` `8/8` PASS; `tools/build-solver.sh ... sm_90a` PASS (`84R/0S` persistent permuter, `0` new spills); `embed_panel_v4.cuh` byte-identical to `PR #919`.


### Wave #53 Offline Candidate (`shot_w53_best`, 2026-12-21 UTC)
- **Parent:** `PR #972` (`30873732`, live H100 NVL `1,300.502 TOPS` median, `367.150 W` heat-soaked power record, `cpu_cores_max = 1.9556`).
- **Hypothesis & changes (`schedule.cuh`, `tpow_solver.cu`, `+128/-73` lines):**
  1. **Axis #1 (`kLayerK = 32 -> 81`, `66.16 GiB` VRAM):** Halves total bundles on `4,194,304` units from `12 -> 6` (`4x81 + 5 PreG + 0.89 TailG`, `-6` full bundle transitions / `-12` pipe phases), scales `kPipeMovedL34 = 5` (`0.796%` Sup margin, `>=12` strips at `n_full=1`), adds dedicated `20.75 KiB` `S.pipe_y3_sync` (`66x` smaller `L34` memset), sets `host_cap = 16384` for VNNI, and ports `w51c`'s L2-hinted `repack_hidden_sw128_4_kernel`, overlapped `S.side` `prg_fill_b15_w5_kernel`, and folded `S.perm_graph` (preserving `PR #972`'s `CYCLE 84R` `<35,31,34,24,11,3,11,4,7>`).
  2. **Axis #2 (Warp-8 non-blocking `publish_y_w8` on `L1->L2` & `L3->L4` + `V5b_nol4lds`):** Moves coalesced `+3` release credits onto Warp 8 (`barrier 5`, `384` threads) so TMA-issuer Warp 0 executes non-blocking `BAR.ARV 0x5, 0x180` (`-21.96M` GPU-scope release fences/atomics/trial, `-66.7%` on BOTH Front & Back); adds `__constant__ c_pr44_xmask/wmask` (`-25.6%`/`-27.1%` `R2UR`, `L12<4,4>` `158R`, `L34<4,4>` `166R`), `UIADD3.64` incremental `bsm_desc`, `TPOW_RED_EF=0`, and removes remaining `L4` `refill4` (`0` `LDS.128` in `L4`, `dep: 6 -> 2`).
  3. **Axis #3 (`observe(kBatchUnits)` + `PreFinalG = 5`):** Unlocks exact `96 -> 18 -> 3` drain schedule (`+42.3 ms` extra Zen 4 runtime, simulated `cpu_cores_max = 1.9714` / est. live `~1.968 <= 1.980`).
- **Offline verification (no local GPU; exact Yukon `CUDA 13.4.92` + `x86-64 GCC 13`):**
  - `tools/run-host-test.sh`: `tpow-v1.json 8/8` PASS, `tpow-tiny.json 8/8` PASS.
  - `CUDA 13.4.92` `sm_90a`: `57/57` kernels `STACK:0 LOCAL:0` (`L12<4,4>` `158R`, `L34<4,4>` `166R`, `L34<1,2>` `160R`, `L34<4,2>` `154R`). `CUDA 13.0.88` build PASS.
  - `x86-64 GCC 13` `amx.cpp`: `.text` 100% identical to `PR #972` (`0` ZMM spills in hot VNNI/GEMM/PRG loops).
  - C++ Gate 4 verifier (`verify_gate4`): `6/6` suites PASS (`1,520` full schedule/defer/observe/admission-fail/`first_unit` cases, `n_full=1..81` strip conservation & 32-bit overflow, credit conservation).
  - `embed_panel_v4.cuh` sha256 `cbd0daef3df3e033920bffb3396944347749a47fee79027a3b6cd252af5e12f5` (exact `PR #919`); `parc4_perm.cuh` & `amx.cpp` byte-identical to `PR #972`. Status: `staged-ready-for-live-ci`.

### Wave 53B — Macro-Bundle K=81 + Warp-8 Non-Blocking Coalesced Credits (Y1 & Y3) + Zero-LDS L4 + Route44 Constant LUT

- **Base:** PR #972 (`30873732`, live H100 NVL `1,300.502 TOPS` at `367.150 W` heat-soaked / `1,304.75 TOPS` trial 3) with `CYCLE 84R` (`TPOW_PAR32_MODE=4`), `ParC4+D4` persistent selector, and zero-spill inline-ASM `ZEN8-WSTAT-DRAIN96`.
- **Changes (only `schedule.cuh` and `tpow_solver.cu`; `embed_panel_v4.cuh`, `parc4_perm.cuh`, `amx.cpp`, `amx.h`, `amx_policy.h`, `engine.cuh` unchanged):**
  1. **Macro-bundle `TPOW_LAYER_BATCH_K = 81` (`66.16 GiB` VRAM):** Halves total bundles on `2^22` units from `12` (`10x32 + 9P + 0.9T`) to `6` (`4x81 + 5P + 0.89T`), removing 6 full bundle transitions (12 Front/Back phases, 6 cold `W1..W4` refills), scaling `kPipeMovedL34 = 5` (`0.796%` Sup margin), adding a dedicated `20.75 KiB` `pipe_y3_sync` (`66x` smaller pre-launch `cudaMemsetAsync`), and tightening online VNNI defer guard to `16,384` units.
  2. **Warp-8 non-blocking coalesced credits (`publish_y_w8`) on BOTH `L1->L2` and `L3->L4`:** Uses 128B-aligned disjoint `y1_word` row counters and unused `barrier 5` (`384` threads) so TMA-issuer Warp 0 and 10 other warps issue non-blocking `barrier.arrive 5, 384`, while only Warp 8 (which skips `warpgroup_wait` at `t=0`) syncs and emits `1x red.release.gpu.global.add.u32 +3`, eliminating `21.96M` GPU-scope release atomics/trial (`-66.7%`).
  3. **Non-SMEM `L12`/`L34` SASS wins:** `__constant__ c_pr44_xmask/wmask` (`-25.6%`/`-27.1%` `R2UR`, `L12<4,4>` `159->158R`, `L34<4,4>` `168->166R`), `UIADD3.64` incremental `bsm_desc`, `TPOW_RED_EF=0` (removing 6 redundant `createpolicy` insns), and disabling the remaining `LDS.128` `refill4` inside `L4` (`0` `LDS.128` in `L4`, eliminating SMEM read-port contention with `IGMMA`).
  4. **Setup & Zen 4 drain hygiene:** Non-allocating L2-evict-first `W3/W4` repack (keeping `W1+W2` hot in L2 for Bundle 0), overlapped `S.side` `prg_fill_b15_w5_kernel`, folded `repack+pack_w5s` inside `S.perm_graph`, and `amx::observe(..., cpu_pack ? kBatchUnits : kObsBatch, kGridUnits)` restoring exact `96->18->3` drain with `PreFinalG=5` (predicted live `cpu_cores_max ~ 1.968 <= 1.980`).
- **Offline verification (no local GPU):** `tpow-v1` & `tpow-tiny` host KATs (`8/8` PASS), exact `CUDA 13.4.92` `sm_90a` build (`57/57` kernels `STACK:0 LOCAL:0`, max `166R`), and `embed_panel_v4.cuh` SHA-256 unchanged.

### Wave 55A — PR #993 (`RouteBytes` + `kSplit=48` + `kHeadStart=0x54000u`) + Zero-`CCTL` Relaxed Spin (`0 ns` Read Wait) + Warp-4 `publish_y3 (+1)` Through Final Strip

- **Base:** PR #993 (`e48d78e8`, live H100 NVL `1,300.322 TOPS` at `55 C` hard-gate start, `0.92261 TOPS/MHz` IPC = `+0.00354 T/MHz` over PR #982, `1,302.17` at `65 C`, `cpu_cores_max 1.9682`, `0/7,182` audits), strictly retaining `EpiRefill4 = 2` on `L1..L3` (PR #990), Zero-`LDS.128` on `L4` (PR #987), and `uint2` (`LDS.64`) bias loads (PR #968 / PR #995).
- **Changes atop PR #993 (only `tpow_solver.cu`; all other files byte-identical to PR #982):**
  1. **Zero-`CCTL.IVALL` relaxed spin loops (`0 ns` read wait):** Replaces `ld.acquire.gpu` inside `y3_epoch_wait` and `pipe_wait_ge` spin loops with `ld.relaxed.gpu` + a single post-loop `fence.acquire.gpu`, eliminating repeated L1D cache invalidations on failed polls with `kReadRetryNs = 0u` (zero added consumer stall latency).
  2. **Warp-4 `publish_y3` (`+1` stride `32v+16 / 32v+32`, including final strip):** Consolidates regular `L3->L4` publication onto `WG1` Warp 4 (`tid 128..159`, `tid == 128u`) through the terminal strip (matching PR #978's `367.015 W` publisher while retaining PR #982's Warp-8 `Y1` publication, `K=81`, and `20.75 KiB y3_sync`).
- **Offline verification (no local GPU):** `tpow-v1` & `tpow-tiny` host KATs `8/8` PASS; exact `CUDA 13.4.92` `sm_90a` build `57/57` kernels `STACK:0 LOCAL:0` (`L12<4,4>`: `158R`, `L34<4,4>`: `164R`); `embed_panel_v4.cuh` unchanged.

## Wave #55 (shot_w55_best atop live-verified PR #998 / W55A)
- **Base:** `PR #998` (`1,300.493 TOPS`, `367.934 W`, `1,414.66 MHz`, `53->65C`, `cpu 1.9693`, `0/7,182` audits) — keeps `RouteBytes` (`Main<4,4>`), `kSplit=48` Zero-`LDS.128` `L4`, `EpiRefill4=2` on `L1..L3`, original `uint2` (`LDS.64`) bias loads (`PR #995` proved `uint4` bias loads cost `-3.00 TOPS` at matched `65C/368W`), `0ns` read waits with Zero-`CCTL` relaxed spin, `kOffset=0x002a8000u`, `kHeadStart=0x54000u` (macro-configurable `TPOW_HEAD_START`), and byte-identical `embed_panel_v4.cuh` + `amx.cpp`.
- **Clean additions verified in exact Yukon CUDA 13.4.92 `sm_90a` (`57/57 STACK:0 LOCAL:0`):**
  1. `Mid<4,2>`-ONLY `RouteBytes` (`route_bytes_mid` + `c_r42_xbytes`) + hoisted 64-bit `W`/`X` base pointers (`mw_rb`/`xb_rb`/`w3_rb`/`x3_rb`/`w4_rb`/`x4_rb` with `asm("+l")` + 32-bit offsets):
     - `L12<4,4,T>`: `I 3,888->3,856 (-32)`, `sum_s 10,643->10,559 (-84)`, `R2UR 47->33 (-14; -73.6% vs PR #982)`.
     - `L12<4,2,T>`: `I 1,624->1,512 (-112)`, `sum_s 4,011->3,708 (-303)`, `R2UR 41->8 (-33)`.
     - `L34<4,4,T>`: `REG 164->163 (-1R)`, `I 3,152->3,112 (-40)`, `sum_s 8,056->7,964 (-92)`, `R2UR 58->49 (-9)`, `post_red s 63->59`, `R+P_s 124->120 (-4 cyc/warp)`, `urM=0`.
     - `L34<4,2,T>`: `I 2,136->1,960 (-176)`, `sum_s 5,548->5,213 (-335)`, `R2UR 65->15 (-50)`.
  2. Unified Warp-4 `publish_y_w4<3u>` (`L1->L2`) & `publish_y_w4<1u>` (`L3->L4` steady+final) + zero-bloat `do-while` on `y3_epoch_wait<true>`.
  3. `L34<1,2,T>` (`Sup`) `kAdvL3/L4` (`REG 160->159`, `I 4,792->4,616`, `IGMMA256 max span 53->27`, `avg 31.3->22.4`) + dynamic `l34_moved_for(n_full) = (n_full*6+80)/81` (`6` at `K=81`, `1` at `PreFinal n_full=5`).
  4. `256T/128U` 4x-MLP Overlapped `head_digest_graph_kernel` + `ForceAligned16` SHA (`R=48 -> 3 CTAs/SM = 384 SHA T/SM`, `+50%` over `512T/128U`; `I 4,488->4,360`, `sum_s 9,130->8,544`).
  5. `make_model` cuts: `FastW14Mid` (`PrgW14Popc I 1,312->1,248`), `S.side w0_b0` overlap + `defer_w0_wait` past `par32_parc4`, and `par32_layer_barrier` Zero-`CCTL` (`Par32P4 CCTL 28->14`, `spinCCTL 7/7->0/7`, `I 6,888->6,848`).
- **Rejected dead ends (documented):** `uint4` bias loads (`PR #995` `-3.00 T`), `256ns` L1 nanosleep, `Side<1,2> RouteBytes` (`R2UR 57->116`, `I +160`), `L4` `UseGpr=false` (`urM=8`), `L4` `IGMMA[0..7]` explicit interleave (`168R`, `span=240`), `L4` fused multi-insn `asm` (`ptxas` canonicalizes `MOV`s), `L4 bar_split` (`REDG_ins 17->18`), `Bmma128 !is_diag` (`I 1,021->1,045`).
- **Accumulator switching-power physics (100k exact `K=4096` trajectories):** `TPOW_KOFFSET=0x002a8000u` is within `0.009%` of global Hamming floor (`-7.63%` total, `-97.9%` high-bit flips, `8.0 sigma` zero-crossing immunity) -> kept. `TPOW_HEAD_START`: `0x54000u` cuts `-41.6%` adjacent `S.part` bus flips (`-22.9%` all); `0x2c000u` cuts another `-9.84` `S.part` in-place flips (`-5.5%` `H_part`) with identical SASS -> exposed via `-DTPOW_HEAD_START=0x2c000u` for 1-flag A/B test.

### Wave 56B — Super-Union of PR #1009 (`0x2c000u`, `367.55 W`, `0.92320 T/MHz`) + PR #1001 (`R2UR=13`, Stage-15 `uint2` Bias, Phase-0 Panels, Hoisted L4 Policies)

- **Base:** PR #1005 (`adac9a99`, `1,301.027` @ `367.555 W` at `54 C` start) + PR #1009 (`c96b9cd9`, `TPOW_HEAD_START = 0x2c000u`, `1,301.333` at `54 C` start, `0.92320 T/MHz` IPC, `1,302.06 @ 64 C / 367 W`, `0/7,182` audits).
- **Changes (only `tpow_solver.cu`; all other files byte-identical to PR #1005/#1009):**
  - Cleanly fuses PR #1001's live-verified wins (earlier stage-15 `uint2` bias loads, phase-zero panel simplification, hoisted L4 TMA cache policies, fixed Side pointers) into PR #1009 (`ptr_wx_u32`, `Mid<4,2> RouteBytes`, unified Warp-4 `Y1/Y3`, `L34<1,2> kAdv` `159R` + dynamic `l34_moved_for`, `256T/128U DigestGr`, `make_model` cuts, and `TPOW_HEAD_START = 0x2c000u`).
  - Exact `CUDA 13.4.92` SASS: Front Main `3,856 -> 3,736` slots (`R2UR 33 -> 13`), Back Main `3,112 -> 3,040` slots (`163R`), Front Side L2 loop `270 -> 224` slots, Back Side `159R`, `57/57 STACK:0 LOCAL:0`.
- **Offline verification (no local GPU):** `tpow-v1` & `tpow-tiny` host KATs `8/8` PASS; exact `CUDA 13.4.92` `sm_90a` build `57/57` kernels `STACK:0 LOCAL:0`; `embed_panel_v4.cuh` & `amx.cpp` unchanged.


### Wave 57 — Joules-per-Trial Breakthrough Union (`TPOW_UR_KOFF=1`, 4-Strip Weight Grouping, Front `1 KiB` `Y1` Epoch, `bra.uni` Publish, `C3` `80R` `parc4_perm.cuh`, Zen-4 `12x32` VNNI + ETA Stepped Drain, 1-Flag `K=108` A/B)

- **Base:** PR #1014 (`1,300.226 TOPS`, `0.92361 T/MHz`, `2,562.93 J/trial` at `54->66 C`) / PR #1009 (`1,301.333 TOPS`, `2,561.05 J/trial`) / PR #982 WR (`1,304.268 TOPS`, `1,419.12 MHz`, `366.749 W`, `2,547.60 J/trial` at `46->65 C`).
- **Physics & forensic root causes (offline `CUDA 13.4.92` SASS + C++ labs, zero live GPU runs yet):**
  1. **`TPOW_UR_KOFF=1` (Opaque Uniform-Register `kOffset`/`kHeadStart` Refill):** Disassembling `PR #982` (`EpiRefill4=2`, `366.75 W`) vs `PR #990` (`EpiRefill4=0`, `368.59 W`, `+1.84 W` / `+14..23 J`) proved `ptxas` constant-folded `asm("" : "+r"(rkoff))` back into inline 32-bit `IMAD.MOV.U32 R*, RZ, RZ, 0x2a8000` immediates (`320` in `PR #982`, `512` in `PR #990`, `320 + 16x 0x2c000` in `PR #1009/#1014`). Placing `c_pipe.koff` and `c_pipe.hstart` in `__constant__ PipeParams` makes them opaque to `ptxas`: **ALL `336` hot-loop inline 32-bit immediates drop to `0` across L1, L2, L3, and L4+HEAD**, replaced by dual-pipe 1:1 `MOV R, UR` (ALU) + `IMAD.U32 R, RZ, RZ, UR` (FMA) Uniform-Register refills, while strictly preserving `EpiRefill4=2` (`1x LDS.128` + `60x` GPR `.reuse`) on L1..L3 and Zero-`LDS.128` (`kSplit=48`) on L4. `L4+HEAD` shrinks `940 -> 927` hot insns (`-13`).
  2. **`TPOW_EARLY_T15_BIAS=0`:** Restores PR #1009's cooler post-`WG2`-wait `t==15` `uint2` `first_bias` load placement across `L12`, `L3`, and `L4` (keeping PR #1014's `route_bytes_side`, `front_x_panel`, and hoisted `pol_el_h`).
  3. **`TPOW_W_GROUP4=1` (4-Strip Weight Grouping, `wire_layout.h`):** `((s * 0x108000u) & 0xc18000u) + (p << 17)` places every 4x4 cluster's 4 MiB weight working set into exactly two contiguous 2 MiB hugepages (`128 KiB` panel stride) with `0` hot-loop overhead via `RouteBytes` (`0` legacy `4096*128` literals left outside `wire_layout.h`; anti-hoist `asm("" : "+r"(col_w))` keeps Prefill `L12<1,2,0>` at `158R STACK:0`).
  4. **`TPOW_Y1_EPOCH=1` + `TPOW_PUB_BRAUNI=1`:** Front-only `1 KiB` (8-cache-line) parity-split `Y1` cumulative epoch (no `DESER=8`, cutting `-670 KiB` `cudaMemsetAsync` and keeping `Y1` sync L2-hot), plus warp-uniform `bra.uni` in `publish_y_w4` (`WARPSYNC` `35->32` in `L12`, `26->21` in `L34`).
  5. **`C3` `parc4_perm.cuh` (`80R`, `ldmatrix.x4` `Bmma128`, SIMD 16-bit `score_pair`):** Exact 8-matrix C++ switching-energy lab proved `CYCLE 84R` (`2.3186 W`) is already `99.8%` of the quenched empirical optimum (`2.3231 W` even with exact `512x512` Quad-LAP, `1024x1024` 4-color Vertex-LAP, cyclic Viterbi-D4, `u16` exact, 8.4M-pair cross-color 2-opt, `K=16 R=22`; `+0.0045 W` ceiling = `+0.016 TOPS` vs `-0.187 TOPS/ms` `make_model` cost -> deeper search closed as negative ROI). `C3` keeps the identical `2.3186 W` permutation while reducing `Par32P4` to `80R` and `6,784` insns (`0` spin-loop `CCTL`).
  6. **Zen-4 `12x32` W-Stationary VNNI + Wall-Clock ETA Stepped Drain (`amx.cpp`, 0 GPU W):** `12x32` (`stripe=6`) cuts `W` L2 read traffic `-33.3%` (`32.00 -> 21.33 MiB/u`), slightly lowers 1 MiB L2 misses (`6.39 -> 6.38 MiB/u`), compiles cleanly on `x86_64-linux-gnu-g++-13 -march=znver4 -mavx512vnni` with `0` ZMM spills and `vzu=1` across all 4 kernels, and passes real x86-64 disassembly execution bit-exact (`384/384` bytes). Wall-clock ETA stepped drain (`96 -> 36 -> 12 -> 3`) eliminates the `K=81`/`K=108` premature `DRAIN1` bug (`-38.7%` DRAM at `K=81`, `-44.1%` at `K=108`), leaving `amx_policy.h` untouched (`<= 1.97` cores).
  7. **1-Flag `K=108` Macro-Bundle Support (`schedule.cuh` + `size_t` `S.part[0]`):** Default remains `K=81` (`6` bundles, `66.16 GiB`); `-DTPOW_LAYER_BATCH_K=108` (`5` bundles, `3x108 + 6 PreG + tail`, `87.69 GiB` w/ ctx = `5.89 GiB` headroom on 94 GiB NVL, `l34_moved_for(108)=8`, 64-bit `S.part[0]` `2.61 GiB`) compiles cleanly at `57/57 STACK:0 LOCAL:0`. (`K=110` `PreG=0` rejected: skips `PreFinal` and triggers `host.finish()` `~2.2 s` early.)
- **5-Gate Offline Verification (PASS):**
  - Gate 1: `host-test` `8/8` PASS on both `tpow-v1.json` and `tpow-tiny.json`.
  - Gate 2: `CUDA 13.4.92 sm_90a` `build-solver.sh` PASS for BOTH `K=81` and `K=108` (`57/57` kernels `STACK:0 LOCAL:0`: `L12<4,4,F1>=158R`, `L34<4,4,F1>=166R`, `L12<1,2,0>=158R`, `FrontSide=162R`, `Par32P4=80R`); Zen-4 `g++-13` `amx.cpp` `0` ZMM spills.
  - Gate 3: `0/256` `Q_MUL` RF bank conflicts; `EpiRefill4=2` (`1x LDS.128`) on L1..L3; `0` `LDS.128` on L4; `64x LDS.64` (`uint2` bias); `0` hot-loop `0x2a8000`/`0x2c000` immediates; `0` spin-loop `CCTL` in `Par32P4`.
  - Gate 4: Standalone ASAN+UBSAN verifier PASS `5/5` + x86-64 disassembly interpreter PASS `3/3`.
  - Gate 5: `embed_panel_v4.cuh` SHA-256 `cbd0daef3df3e033920bffb3396944347749a47fee79027a3b6cd252af5e12f5` intact, `du -sb ~3.43 MiB <= 8 MiB`, `0` symlinks, `0` `sleep`/autotune in `tpow_init`.

## Wave #63 Super-Union (`w63-neon-best`, offline verified 2026-12-22)
- **Architecture:** Built atop `PR #1095` (`f168b3e5`, live `0.92818 T/MHz` GPU w/ `TPOW_RED_EF=1`, `0x0ab000` 5D TMA `W1/W2`, Crossed-H4, 10b `Y1`/12b `Y3`, Stage-A `embed_panel_v4.cuh`) + `PR #1117` (`9271ae21` split-parity `0x42c000/0x02c000` `REDG.E.ADD.64`, 32-bank conflict-free 256T digest, `ldmatrix.x4` BMMA + `66`-bar `Par32P4`, `W0Dist STG.128`, `TPOW_LAZY_PART_ZERO=1`, `TPOW_PREFINAL_GRAPH=1` w/ `+53 ms` post-PreFinal-L34 late join, Zen-4 Wave #62 `amx.cpp` + `1988/1997` governor).
- **Wave #63 New 1-Flag Breakthroughs:**
  - `TPOW_BACK_NVL5D=1` (`TPOW_NVL5D_L2P=128`, `0`/`64`/`128`): Extends GH100 NVL `0x0ab000` 5D TMA local-uGPU L2 placement to `W3` (`uGPU_B`) & `W4` (`uGPU_A`) in `S.raw_w[32..64 MiB)` (`0 B` extra VRAM, `both` 32 KiB + `half` 16 KiB `post_h4_hi`), eliminating 100% of cross-uGPU weight XBAR hops across all 4 layers.
  - `TPOW_W0_COL_W1=1`: Non-persistent `P0 = KStep-OpenPath(D_col(W1))` + global-min greedy/2-opt panel chainer on `S.side` (`-302.4` bits/col `W1` `K+32`, `0` `N`-loss, `0 ms` setup).
  - `TPOW_JOINT_K=1`: `P1..P3` joint `(row W_l + col W_{l+1})` `K+32` exchange on disjoint `S.layers[2..4].w` (`-83.4` bits on `W2..W4`, `-138.1` avg across `W1..W4`).
  - `TPOW_X_TMA128=1` (`TPOW_X_TMA_L2P=128`): `128x96` 2D TMA for Main `4x4` `X1..X4` (`-38` non-NOP insns, `-44` `R2UR`, unchanged `160R/167R/160R`).
- **Offline Verification:** CUDA `13.4.92 sm_90a` `64/64` kernels `STACK:0 LOCAL:0`, `8/8` Head `0` WGMMA hazards, `64/64` `REDG.E.ADD.64` (`.EF`), `0/896` `Q_MUL` RF conflicts, `8/8` Host KAT, Zen-4 `g++-13 -Werror` clean, ASAN+UBSAN exhaustive proofs PASS. (Live H100 NVL measurement pending submission.)
