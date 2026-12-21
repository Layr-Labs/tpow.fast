# Power physics of the hidden GEMM (opus-power, 2026-12-19)

How these were measured: standalone microbenches on `h100-sxm-1` (H100 SXM 80GB, 700 W cap, CUDA 13.4) plus real 400 W
`h100-nvl-vm-1` checks run by silicon-lab. Sources are in `/scratch/charles_lanier/tpow-swarm/opus_power/mb/`:
`mb.cu` (wgmma operand patterns), `clk.cu` (clock probe), `tma.cu` (TMA with a dedicated producer warp).
Solver patches are in `.../opus_power/patches/`.

Every number below was measured. Unless stated otherwise, it is from a uncapped half-chip microbench (64–66 SMs,
about 1840 MHz, random int8, wgmma m64n256k32 SS, 3 WGs, accumulators preloaded with kOffset=0x140000).

## 1. Tensor-mode clock gap is a fixed policy, not di/dt droop
- Plain FFMA or idle kernels: clock64/globaltimer = 1.007x the NVML clock.
- wgmma kernels: 0.946x on SXM at 1980 MHz. The ratio is the same for 1 SM (132 W), 16 SMs and 66 SMs (520 W), and
  stays the same with 16 us idle gaps between bursts.
- NVL (silicon-lab): 0.905 at grid=1 (97 W) and 0.912 at grid=132 (395 W).
- Conclusion: no NAPLL/droop smoothing lever exists. The effective clock is NVML x a fixed tensor ratio.

## 2. Where wgmma power goes (66 SMs: 480 W total, 124 W idle GPU)
| operand pattern | W |
|---|---:|
| random A, random B | 480 |
| B = 0 | 218 |
| A = 0 | 320 |
| **all 256 B rows identical (random over k)** | **278** |
| B identical across instructions (rows random) | 481 |
| B rows r and r^1 identical | 415 |
| B rows r^2 / r^4 / r^8 identical (SW128 layout) | 480 / 482 / 478 |
| A rows identical | 461 |
| accumulator init 0 instead of 0x140000 | 500 |
- **About 205 W (42% of total power) is B row-to-row toggling inside an instruction.** Changing B between instructions
  costs nothing. The row order is one global permutation over 4096-byte random rows, so the best possible ordering
  cuts this by only about 2% (min Hamming distance ≈ mean − 3.5σ, with σ = 90 bits on 16384). D4 chaining already
  harvests most of that.
- Signedness (s8/u8 for A and/or B): within ±1%, dead end.
- Accumulator chaining: 1 wgmma per commit costs +5% energy. 4 or 8 per commit is optimal (current code: 4).

## 3. TMA L2->SMEM cost tracks delivered bytes, and half of it is data toggling
Dedicated producer warp; wgmma throughput held at 128 cyc/mma; 37.9 KB per 1024 cycles per CTA:
- unicast, random data: +162 W
- unicast, all-zero data: +77 W
- 16-CTA multicast 2x8 (L2 reads 12.7 KB): +84 W
- 16-CTA multicast 4x4 (L2 reads 9.4 KB): +84 W
- So once multicast is in use, cutting L2 reads further buys nothing. What costs energy is bytes landing in SMEM, and
  about 50% of that is data-dependent.
- Solver confirmation: a 4x4 main cluster instead of 2x8 (per-CTA L2 reads 19 -> 14 KB/panel, 12/12 exact) measured
  -0.05% on SXM (reverted). dev-tile256x224 measured 2x8 > 4x4 by 6 MHz on NVL.

## 4. Fusing L1+L2 to keep activations L2-resident: dead end
- `TPOW_FUSE_L12` (patch `fuse_l12.patch`): one persistent dataflow launch per grid that interleaves L1 and L2 tiles.
  Per-row ready counters (per-warp deferred release, early acquire probe); a CTA waiting on rows defers its next-tile
  prefetch to avoid self-deadlock (needed for the supplemental pairs, which use lag 8). Passes 12/12.
- NVL 400 W: **-3.83% (-45 MHz)**, efficiency only -0.35%. W1+W2 = 32 MiB does not fit a 30 MiB uGPU L2 half.
  Adding `discard.global.L2` makes it -6.1% (discard is expensive).
- SXM breakdown: about -2.2% from W thrash (same-W probe), about -1% structural (no KREUSE, alternating layers), and
  sync at 0.4% after the deferred-release fix (1.1% before it).
- L0+L1 (W0 + W1 = 16.25 MiB) avoids the thrash, but the gross ceiling is only about +1.9% (embed pass about 1.3% +
  L1 X HBM reads about 0.56%) against at least 1–2% structural cost. Not built.

## 5. Overlapping embed(b+1) with L4+head(b): does not fit
- The idea: run L4+head on 128 CTAs × 132 steps (112 main + 8 mid + 8 side-tail cover exactly 1056 row tiles,
  so no supplemental rows are needed) and give the 4 freed SMs to embed(b+1). act[0] is free during L4.
- Probe (`-DTPOW_EMBED_SMS_PROBE`, SXM, 83b38fc): embed on 4 SMs takes about 44 ms/bundle at 1770 MHz, and on 8 SMs
  about 20 ms. With all 132 SMs it takes 2.2 ms.
- On NVL, L4+head is about 42 ms/bundle at about 1275 MHz, so a 4-SM embed (about 61 ms at that clock) overruns it.
  8 SMs does not tile 16896 tiles evenly. Running L3+L4 on 128 SMs with a third act buffer costs +2.6 ms against the
  2.2 ms saved. Dead end.

## 6. Accumulator `kOffset` 25-point carry-boundary, popcount & polarity curve (`carbon-carry-l2`, 2026-12-19)
Measured on `0faea6c` via (a) 128-step `K=32` `IGMMA` Monte-Carlo toggle/popcount simulation (`σ_full = 349,536`), (b) 66-SM edge-synced GSP millijoule wattmeter (`koff_wattmeter_v2`, `MMA_64x256x32_S32S8S8_SS_TN_SATURATE` + `IMAD(Q_MUL)` + `50/50 mov+lop3` immediate refill, 2 waves @ iso-`1,830.0 MHz` on `h100-sxm-1`), (c) 24-binary `2^21`/`2^22` SXM sweeps (`700 W`), and (d) soaked `66-68 C` `2^22` Full-VNNI ABBAs on `400 W` `h100-nvl-vm-1`:

| `kOffset` (`TPOW_KOFFSET`) | `KPop` | `WalkTog` / `Hi16Tog` | `MeanPop` | 66-SM Iso `1830 MHz` (`Wave 2` / `2-Wave dW`) | `700 W` SXM `dTOPS` | Physical Regime |
|---|---:|---:|---:|---:|---:|---|
| `0x00000000` (zero) | 0 | `1200.1` / `177.3` | `15.97` | `507.50 W` (`+18.15 W`) | `-35.51` | 32-bit sign-flip ripple (`0 <-> -1`) |
| **`0x00140000` (base)** | **2** | **`1114.2` / `91.35`** | **`10.62`** | **`488.82 W` (`0.00 W`)** | **`0.00`** | **97.8% toggle cut, lowest `MeanPop`** |
| `0x00150000` (alt `16..20`) | 3 | `~1113` / `~90.5` | `~11.1` | `489.01 W` (`+0.31 W`) | `-0.73` (`2p` `2^22`) | `+0.5` `MeanPop` cancels tiny carry cut |
| `0x00180000` / `0x00280000` | 2 | `1116.5` / `93.7` | `11.00` | `488.40` / `487.02 W` (`+0.27` / `-0.68 W`) | `+0.28` / `+0.82` | Midpoint / shifted `0x140000 << 1` |
| `0x002A0000` (alt `17..21`) | 3 | `~1113` / `~90.1` | `~11.1` | **`485.88 W` (`-1.09 W`)** | `-0.09` (`2p` `2^22`) | **NVL `3p` `2^22`: `+0.10` mean / `+0.15` med** |
| `0x002A8000` (alt `15..21`) | 4 | **`1112.3` / `89.46`** | `11.24` | `486.39 W` (`-0.52 W`) | `+0.70` (`2p` `2^22`) | **NVL `5p` `2^22`: `-0.04 W Pss`, `+0.16` med** |
| `0x00300000` (`3σ` `[2^21,2^22]`) | 2 | `1122.2` / `99.33` | `11.50` | `487.19 W` (`+1.01 W`) | `-1.81` (`3p` `2^22`) | Zero-crossings flip bit 20 (`0x300000<->0x2FFFFF`) |
| `0x00550000` (alt `16..22`) | 4 | `1113.2` / `90.41` | `11.72` | `486.29 W` (`-0.02 W`) | `-0.10` (`3p` `2^22`) | `+1.1` higher `MeanPop` offsets carry arrest |
| `0x00200000` / `0x00400000` / `0x00800000` | 1 | `1129..1143` / `106..121` | `11.0..12.0` | `489.2..494.2 W` (`+1.6..+8.1 W`) | `-8.2 / -10.9 / -16.3` | **`2^B` trap**: zero-crossings ripple to bit `B` |
| `0x00C00000` .. `0x18000000` | 2 | `1136..1172` / `114..149` | `12.5..15.0` | `490.1..502.6 W` (`+4.3..+17.2 W`) | `-4.9 .. -23.6` | Rising `B` carry ripple + rising `MeanPop` |
| `0x20000000` / `0x40000000` | 1 | `1186..1193` / `163..170` | `15.0..15.5` | `506.4..508.6 W` (`+21.4..+23.4 W`) | `-19.2 / -31.9` | `30`-bit zero-crossing carry cascade (worse than `0`) |
| `0xFFEC0000` (`-0x140000`) / `0xFFD00000` (`-0x300000`) | 13 / 11 | `1114.3 / 91.5` & `1122.2 / 99.3` | **`21.38 / 20.50`** | `492.58 / 490.86 W` (**`+3.76 / +3.67 W` vs `+`**) | `-1.91 / -2.90` | **`1`-bit state costs `+0.35-0.41 W/bit` @ 66 SMs** |

- **Conclusion**: Two competing physical mechanisms govern accumulator power: (1) dynamic carry-ripple toggles across `S_m`'s ~9 zero-crossings per dot product (making every `pop=1` `2^B` offset a severe carry trap), and (2) static `1`-bit RF/accumulator cost (`~0.38 W` per static `1`-bit across 66 SMs, penalizing negative offsets by `+3.7 W`). `0x00140000` already captures `97.8%` of theoretical toggle savings (`177.3 -> 91.35` vs `89.46` floor) at minimum `MeanPop` (`10.62`), leaving `0x002A0000`/`0x002A8000` within `±0.15 TOPS` (`-0.04 W`) noise on `400 W` NVL. Keep `0x00140000u`.

## 7. TMA `cuTensorMapEncodeTiled` `l2Promotion` (`4x4` `X x W` + `W0`) vs 1D `cp.async.bulk` (`carbon-carry-l2`, 2026-12-19)
- Replacing 1D `cp.async.bulk` (`UBLKCP`) in `hidden` with 2D `__grid_constant__ CUtensorMap` `cp.async.bulk.tensor.2d` (`UTMALDG.2D`, `SWIZZLE_NONE`, `12/12` exact, `STACK:0`, `-48` SASS insns in `H0` `1464->1416` & `H1` `1608->1560`) across all 16 `(X_L2P, W_L2P) in {NONE, 64B, 128B, 256B}^2`:
  - `X_L2P = 256B` regressed `-8.4 to -12.7 TOPS` on all 4 `W_L2P` (over-promoting streaming `X` evicts `16 MiB` `W`); `W_L2P = 256B` lost `-2.07 TOPS` (`2^22` SXM ABBA); `embed` `tmap_w0` `NONE / 64B / 256B` lost `-0.58 / -0.96 / -1.18 TOPS` vs `128B` base.
  - Although low-promotion `UTMALDG.2D` (`64B/64B` and `NONE/128B`) saved `-0.54..-0.73 W` on `700 W` SXM, every `UTMALDG.2D` variant lost **`-0.10% to -0.22%` `eff` (IPC)** from 2D tensor-map TMA box translation latency, losing **`0/2` (`-1.491 mean / -1.229 med TOPS`, `dSMm = +1.63 MHz`, `dEff = -0.00223`)** on real `400 W` `h100-nvl-vm-1` `2^22` Full-VNNI ABBA. Keep 1D `UBLKCP` + `W0` `L2_128B`.

## 8. `9`-page `act_ring` stride/base coloring & `L4`-only `X`/`W` cache-hint sweeps (`carbon-carry-l2`, 2026-12-19)
- `kGridActBytes = 792 MiB` (`396 x 2 MiB`) is already `2 MiB`-hugepage aligned. Soaked `2^22` SXM ABBA (`12/12` exact) falsified virtual slot-stride padding `+4K .. +2112K` (`+64K`: `-0.43 TOPS`, `+128K`: `-0.11 TOPS`, `+256K`: `-0.61 TOPS`, `+512K`: `+2.91 W`, `+2048K`: `-0.71 TOPS`) — Hopper's PA-to-HBM3 channel/L2 hash operates on physical hugepages scrambled by VMM — while non-`2 MiB` base offsets (`+64K/+256K/+1M`) lost `-2.2 to -9.8 TOPS`.
- `L4`-only `X` `evict_first` (keeping `L1..L3` `X` normal LRU) lost **`-8.87 TOPS` (`-10.9 MHz`)** by evicting `16 MiB` `W_1..W_3`; fractional `X` `EF 0.5` (`-5.65 TOPS`), `evict_unchanged` (`-6.66 TOPS`), `L4` `X` normal (`-4.97 TOPS`), and `W` `EL 0.5` (`-1.95 TOPS` `2^22` ABBA) all regressed. Unpadded `792 MiB` `act_ring` + `X = EF 1.0` (`L1..L4`) + `W = EL 1.0` is strictly optimal.

## 9. Exact 256-row B-operand + TMA W-wire power graph (`carbon-b-physics`, 2026-12-19)

Measured with edge-synchronized GSP `TotalEnergyConsumption` mJ integrators (`±0.15–0.20 W` mid-flight accuracy, `0.800 s` 8-tick window after `160 ms` settle) in `b_physics_probe_v2` and `q_matrix_probe` (`TPOW_W_SWIZZLE=32` preswizzled linear TMA + `SW128` descriptor + `Cluster<2,8,1>` pure TMA `W`-multicast, `REG:154/25 STACK:0`) on both `h100-sxm-1` (`64` SMs @ `1,859 MHz` `f_eff`, `112` SMs TMA @ `13.28 TB/s`) and real `400 W` `h100-nvl-vm-1` (`64` SMs @ `1,618 MHz` `f_eff`, `112` SMs TMA @ `12.46 TB/s`, and `132` SMs @ `400 W` cap).

### 9.1 Complete `wgmma.m64n256k32` `B`-row toggle decomposition (`SW32`, `N ∈ [0, 255]`)
| Pattern (`N ∈ 0..255`) | H100 NVL `64` SM (`1,618 MHz`) | H100 SXM `64` SM (`1,859 MHz`) | H100 NVL `132` SM (`400 W` cap) | Physical meaning |
|---|---:|---:|---:|---|
| `random A, random B` | `294.7–314.9 W` | `471.4–474.8 W` | `392.4 W`, `1,373.9 MHz` (`1,485.7 T`) | Random baseline |
| `b_same_inst` (const across `K`) | — | `+0.6 W` (`0 W`) | — | Zero K-tile `t -> t+1` toggle |
| `b_all_same` (all `256` rows equal) | **`-112.2 .. -116.72 W`** | **`-187.3 .. -192.9 W`** | `275.9 W`, `1,555.1 MHz` (`1,681.6 T`) | **100% of `B`-row toggle power** |
| `iq_01_only` / `iq_23_only` | **`-19.4 W` / `-18.8 W`** | **`-34.4 W` / `-33.8 W`** | — | Single intra-quad edges `(0->1)` and `(2->3)` |
| `iq_12_only` / `iq_30_only` | **`-17.4 W` / `-16.8 W`** | **`-31.8 W` / `-29.6 W`** | — | Single intra-quad edges `(1->2)` and `(3->0)` (`1.11:1` in WGMMA) |
| `clq_2` (`r & ~1`: `0==1, 2==3`) | **`-39.6 W`** | **`-64.6 W`** | `391.0 W`, `1,508.5 MHz` (`+145.5 T`) | `34.4%` of total `B`-row toggle |
| `iq_12_30` (`1==2, 3==0` in quad) | **`-35.2 W`** | **`-61.2 W`** | `390.7 W`, `1,498.9 MHz` (`+135.1 T`) | `32.6%` of total `B`-row toggle |
| `sh_34_only` (`3==4` cross-quad) | `+3.7 W` (`~0 W`) | `+2.9 W` (`~0 W`) | — | **Zero** `3 -> 4` cross-quad transition |
| **`clq_4` (`r & ~3`: 4-row quads)** | **`-75.1 .. -81.84 W` (`70.1%`)** | **`-129.6 W` (`69.1%`)** | `345.6 W`, `1,559.8 MHz` (`+201.0 T`) | **100% of intra-quad 4-cycle (`0->1->2->3->0`)** |
| `clq_8` (`r & ~7`: 8-row cliques) | `-79.6 W` (`0.0 W` vs `clq_4`) | `-130.4 W` (`-0.8 W` vs `clq_4`) | — | **Zero** `q <-> q+1` (`r -> r+4`) interaction |
| `clq_16` / `clq_32` / `clq_64` / `clq_128` | `-96.2` / `-104.8 W` | `-159.3` / `-173.7` / `-184.0` / `-187.7 W` | `311.7 W` (`clq_16`) | Exact `1/2, 3/4, 7/8, 15/16` telescoping of `q -> q+2` |
| **`clq4_mod8` (`(r % 8) & ~3`: 2 vecs)** | **`-116.72 W` (`100.0%`!)** | **`-187.2 W` (`99.95%`!)** | `276.1 W` (`= b_all_same`!) | **Even & odd quads have `0.0 W` interaction; remaining `29.9%` (`-34.88 W` NVL / `-57.6 W` SXM) is 100% inside `q -> q+2` (`r -> r+8`)** |
| `xor_2/4/8/16/32/64/128` | `~0 W` (`mod_16..128`: `0 W`) | `-2.0 .. +2.6 W` (`xor_8`: `-5.3 W`) | — | Non-cyclic pairs & `phys_xor4` (`k^16`): `0 W`; `k_xor1..8`: `0 W` (`k_xor16`: `-8.6 W`) |

### 9.2 Directed `q -> q+2` `ROT1` (`c -> (c + 1) & 3`) transition (`q_matrix_probe`)
Measuring all 16 single-pair `(q, c1) == (q+2, c2)` entries and all 6 $S_4$ permutations inside the `-34.88 W` NVL (`-55.40 W` SXM) `q -> q+2` budget revealed why `mod_8` (`perm_id`: `(q, c) -> (q+2, c)`) only captured `-6.35 W` NVL (`-11.14 W` SXM):
- **`perm_rot1` (`(q, c) -> (q+2, (c + 1) & 3)`):** **`-27.17 W` NVL / `-42.75 W` SXM (`4.28x` larger than `perm_id`)** — individual NVL `64`-SM edges `(0->1) = -5.52 W`, `(1->2) = -5.50 W`, `(2->3) = -4.46 W`, `(3->0) = -4.98 W`.
- **`perm_id` (`(q, c) -> (q+2, c)`):** **`-6.35 W` NVL / `-11.14 W` SXM** (`perm_rot1 + perm_id = -33.52 W = 96.1%` of total `q -> q+2` power).
- **Reverse `perm_rot3` (`c -> (c + 3) & 3`):** `-0.55 W` NVL (`~0 W`, strictly directed `q -> q+2, c -> (c+1)&3`); `perm_rot2` (`c ^ 2`): `-0.80 W` (`~0 W`).

### 9.3 Pure `TMA` `2x8` multicast `W`-wire (`0` WGMMAs, `112` SMs @ `12.46 TB/s` NVL / `13.28 TB/s` SXM)
- `tma_zero`: `-97.3 W` NVL / `-136.8 W` SXM; `tma_b_all_same`: `-66.6 W` NVL / `-93.7 W` SXM; **`tma_clq4` (`0==1==2==3`): `-63.2 W` NVL (`94.9%` of row-dependent TMA power) / `-79.7 W` SXM**.
- Inside each `128 B` cache line (`4 x 32 B` beats in `SW32` panel layout): `(0->1) = -21.25 W`, `(1->2) = -21.00 W`, `(2->3) = -21.25 W` (**all 3 equal**), whereas **`(3->0) = 0.0 W` on NVL** (no TMA wrap-around) and cross-line `3->4` / `phys_xor4` / `mod_8` = `0.0 W`.
- **Combined 132-SM NVL in-solver (`WGMMA + 3.63 TB/s W-TMA`) degree-6 graph weights:**
  - Intra-quad 4-cycle: **`W_01 = 32.37 W`, `W_12 = 29.60 W`, `W_23 = 31.56 W`, `W_30 = 22.68 W`** (`10 : 9 : 10 : 7` — `3->0` is the unique TMA-silent cool edge, whereas `1->2` is nearly as hot as `0->1` and `2->3`).
  - Inter-quad `q -> q+2` (mod `64` per `256`-row `N`-tile): **`W_rot1 = 36.68 W` (`9.17 W/edge`)** + **`W_id = 8.57 W` (`2.14 W/edge`)**.

### 9.4 Silicon-calibrated `TPOW_SILICON_PERM=1` 6-axis Hamming & `400 W` NVL `2^22` ABBA verification
- Replacing `4:1` + `D4_GUARD41` + `perm_id`-only chaining with `quad_fast_4b_u8` (`10:7` hot-vs-cool step-3 closure, `2x` thread parallelism) + `d4_quad_chain_1q_u8` (`1` quad/thread, `32:23:30:0` intra-quad excess + `30 * ROT1 + 7 * ID` with forward-directed `tpos >= 62` cycle closure, `STACK:0 LOCAL:0`):
  - `G=1024` (`TPOW_QUAD_4096=0`, `1.248 ms` vs `1.258 ms` base): `H12: 16,219 -> 16,137 (-82 bits)`, `Hrot1: 16,381 -> 16,257 (-124 bits)`, predicted `ddW = -0.303 W`; measured `400 W` `h100-nvl-vm-1` `2^22` ABBA (`67–69 C`): **`+0.547 TOPS` (`2/2`, `-0.14 W Pss`) GPU-pure**, **`3/3` cooler (`-0.15 W Pss`, `+0.215 TOPS` `2/3`) Full-VNNI atop `0faea6c`**, and **`+0.155 med / +0.721 mean TOPS` (`2/3`) Full-VNNI atop `026bb34`** (`6/8` post-soak pairs won overall).
  - `G=2048` (`TPOW_QUAD_4096=1`): `H12 = 16,115 (-104 bits)`, `Hrot1 = 16,249 (-132 bits)`, predicted `ddW = -0.444 W` (`-0.141 W` vs `G=1024`, confirmed **`dPej = -0.15 W` `2/2` & `dPss = -0.14 W` `2/2`** on NVL GPU-pure); atop `026bb34` (`2.01x` `BMMA_AND`), won **`5/6` post-`67 C` Full-VNNI pairs (`+0.159 med / +0.139 mean TOPS`)**.
  - `G=4096` (`TPOW_QUAD_4096=2`, `bmma64`, `6.25 ms`, `ddW = -0.580 W`): `-0.639 TOPS` (`0/2` vs `G=1024`, `+5.0 ms` `make_model` exceeds `-0.11 W` `dPej`). Single-row, hot-pair, and Quad-$D_4$ `2-opt` improved `< 0.002 W` for `+0.4..+5.7 ms` (abandoned).

## 10. `K`-axis (`k_xor16`), `A`-operand (`am_xor8`), & `P_0` / `N`-tile ROI falsification (`neon-radical-arch`, 2026-12-19)

Measured in `ka_physics_probe.cu` on `h100-sxm-1` (`64` SMs @ `1,830.0–1,842.0 MHz` `f_eff`, `SW_A=64, SW_B=32`, GSP energy integrator `±0.2 W`, plus `112`-SM pure `Cluster<2,8,1>` TMA `W`-wire) to evaluate free `P_0` (`embed -> L1`) `K`-column matching, `256`-row `N`-tile reordering, and `A`-operand (`X`) structure:

| Axis / Pattern | Raw `dW` vs anchor (`64`-SM SXM) | Thermal-corrected `dW` | Physical mechanism & additivity |
|---|---:|---:|---|
| `B` `K`-axis: `bk_all32` / `bk_all128` | **`-17.60 W` / `-17.59 W`** | **`-17.6 W`** | 100% of `B` `K`-axis toggle is intra-`K32` (`bk_step32 = 0 W`) |
| `B` `K`-axis: `bk_xor16` (`k <-> k^16`) | **`-8.07 W`** (`+0.8 W` `T` drift) | **`-8.9 W`** | Exact byte-aligned `k <-> k^16` (`lo8 = -4.1 W`, `hi8 = -3.4 W`; `rot4/rot8 ~ 0 W`) |
| `B` `K`-axis: `bk_clq16` / `bk_mod8` / `bk_mod2` | `-0.76 W` / `-4.47 W` / `-6.92 W` | `-4.1 W` / `-8.6 W` / `-11.9 W` | `bk_clq2/4/8 ~ 0 W`; `k^8 = 0 W`; `k^16` is the dominant pairwise bond |
| Additivity: `(bk_xor16 + bn_clq4) - bn_clq4` | **`-10.40 W`** (`T: 46->45 C`) | **`-9.5 W`** | **100% additive** with `B` `N`-row `clq_4` (`-123.85 -> -134.26 W`) |
| TMA `W`-wire (`112` SMs): `tma_k_xor16` / `tma_k_all32` | `-0.27 W` / `-14.91 W` | `0.0 W` / `-14.9 W` | Zero `k^16` effect on TMA `W`-wire (`tma_clq4_ref = -92.13 W`) |
| `A` `M`-axis: `am_all192` / `am_wg64` | **`-19.40 W` / `-18.91 W`** | **`-19.4 W` / `-18.9 W`** | Zero cross-warpgroup `A`-row toggle |
| **`A` `M`-axis: `am_xor8` (`r <-> r^8`)** | **`-17.09 W`** (`+1.9 W` `T` drift) | **`-19.0 W`** | **~100% of `A`-row toggle power is `r <-> r^8` inside each 64-row WG** (`clq2/4/8`, `xor2/4/16/32`, `mod16 = 0 W`; `clq16/32, mod8 = -19 W` only because they satisfy `r == r^8`) |
| `A` `K`-axis: `ak_all32` / `ak_clq16` / `ak_xor16` | `-8.09 W` / `-4.14 W` / `+0.31 W` | `-8.1 W` / `-4.1 W` / **`0.0 W`** | `abk_xor16 = -9.60 W` (`100%` from `B`); `a_zero = -158.50 W` |

- **Falsification of `P_0` (`embed -> L1`) `K`-column matching, `256`-row `N`-tile reordering, and `X` `r^8` matching**:
  1. Scaling `-9.5 W` (`64`-SM SXM @ `1,830 MHz`) to `132`-SM `400 W` NVL (`1,280 MHz`, `~0.80x` ratio) gives `~7.6 W` across all 4 layers = **`~1.90 W` total `k_xor16` budget on `L1` alone**. Pairing 4,096 random `32,768`-bit columns of `W_1` (`sigma = 90.51` bits) yields at most `~3.2 sigma = 1.77%` Hamming reduction -> **`-0.034 W` ceiling (`+0.20 TOPS` gross)**, smaller than the `~0.12–1.0 ms` `make_model` transpose + BMMA + matching cost (`-0.2..-1.8 TOPS`).
  2. For `L2..L4`, `wire::logical(p ^ 16) = wire::logical(p) ^ 2` stays strictly inside each 4-row quad of `W_{l-1}`, so reordering the 16 independent `256`-row `N`-tiles of `W_{l-1}` has **`0.0 W` effect** on `W_l`'s `k_xor16`.
  3. Pairing dynamic `X` rows across `r <-> r^8` requires `O(N^2)` matching over `202,752` rows plus an extra `6.64 GiB` activation read/write pass (`> 2 ms`) for `<= 0.36 W` — decisively negative ROI.

## 11. Hopper `sm_90a` INT8 WGMMA Sign/SAT/BATCH/Swizzle/MSB Physics & `132`-SM GPC Cluster Co-Residency (`neon-radical-arch`, 2026-12-19)

Measured in `radical_physics_probe2/3/4.cu` (`h100-sxm-1`, `64` SMs locked at `1,980.0 MHz`, `1.4 s` 13-tick GSP ABA `±0.2 W`, `SW_A=64, SW_B=32`) and `probe_clusters.cu` (`132` SMs, `231,488 B` dynamic SMEM):

| Experiment (`64`-SM SXM @ `1,980.0 MHz`, ABA vs `S8xS8 SAT=1 kOff=0x00140000`) | `dW` | `dJ` | Verdict |
|---|---:|---:|---|
| **`S8xS8 SAT=0`** (no `.satfinite`) vs `SAT=1` (`probe2`) | `-0.07 W` | `0.00%` | Saturation mux is `0.0 W` (`dMs = +0.02 ms`) |
| **`S8xU8 SAT=1`** (`campaign.md` `h2` mode, `probe2`) | **`+4.77 W`** | `+0.98%` | **HOTTER** than `S8xS8` (explains why `h2` failed) |
| **`U8xS8` (`A + 128`, 0 runtime cost via `b_folded += 0x80000000u`)** (`probe2/4`) | `+0.01 W` (`kOff=0x400000`, rand `B`); `-0.31 W` net (`B=clq4`); **`+5.51 W`** if acc dips `< 0` (`kOff=0x140000`) | `0.00%` / `-0.09%` | Dead end: `0.0 W` on random `B` (`-0.56 W` `S8xS8` @ `0x400000`), high carry-risk if `kOff` too small |
| **`U8xU8 ScaleOut::Zero`** (`0` `kOffset` MOVs, 2-stage `K=4096`, `probe4`) | Raw **`-0.89 W`** (rand `B`) / `-0.47 W` (`clq4`) -> **`+1.51 W` / `+1.37 W` WITH `128x IADD3 + 32x DP4A`** | Raw `-0.22%` -> **`+0.29%` / `+0.38%` WORSE** | **Decisively falsified**: mandatory per-tile `A` row-sum compensation burns `+2.40 W` (`+1.51 W` net hotter than `S8xS8 kOff=0x140000`) |
| `S8xS8 ScaleOut::Zero` / `kOff=0x02000000` (`probe3/4`) | **`+13.91 W`** / **`+7.55 W`** | `+2.84%` / `+1.59%` | Confirms §6: `0x00140000` is the optimal offset |
| **Sign-bit (`MSB`) asymmetry (`probe2`, `T=56–58 C`, rand `491.5 W`)** | `B_msb=0`: `-23.4 W`, `B_msb=1`: `-22.8 W`; **`A_msb=0`: `-11.3 W` vs `A_msb=1`: `+5.7 W`** | — | `B` bit-7 is symmetric; **`A` has a `17.0 W` sign-extension asymmetry** (`A < 0` burns `+17.0 W` more than `A >= 0`) |
| **WGMMA `BATCH` & pipeline (`probe3`, exact `K=4096` equal resets)** | `B=4 w<0`: **`+1.40 W`** (`+0.19% J`), `B=4 w<1`: `+2.02 W` (`+0.31% J`); `B=8 w<1`: `+0.29 W` (`-0.06% J`); `B=16 w<0/1`: `+0.21/+0.09 W`; `B=32 w<0`: `+0.04 W` | Floor @ `B=8` | Confirms `WGMMA_BATCH8=2`; power benefit **saturates at `BATCH=8`** |
| **SMEM swizzle modes (`probe2`)** | `SW_A=64 SW_B=128`: `+0.52 W`; `SW_B=64`: `-0.21 W`; `SW_A=128 SW_B=32`: `-0.30 W`; `SW_A=32 SW_B=32`: `+0.13 W` | `~0%` | Current `SW_A=64, SW_B=32` is already optimal |

- **GH100 `132`-SM GPC Cluster Co-Residency Proof & Global Minimum-L2-Traffic Packing Theorem (`probe_clusters.cu` + `probe_4grid_topo.cu`, `231,488 B` SMEM/CTA, verified identically on both `60 MiB` `h100-nvl-vm-1` and `50 MiB` `h100-sxm-1`)**:
  - `cudaOccupancyMaxActiveClusters` (`cs = 1..16`, identical on `h100-nvl-vm-1` and `h100-sxm-1`): `cs=1->132`, `cs=2->66 (132)`, `cs=3->39 (117)`, `cs=4->30 (120)`, `cs=5->22 (110)`, `cs=6->17 (102)`, `cs=7->15 (105)`, `cs=8->15 (120)`, `cs=9->9 (81)`, `cs=10..16->7 (70..112)` — confirming both dies share the `6 x 18 + 16 + 8 = 132` GPC topology (`6` full `18`-SM GPCs + `1` `16`-SM GPC + `1` `8`-SM GPC `GPC 0`, `sm = {0,1,16,17,32,33,48,49}`).
  - **Correction (`carbon-side2x2`, 2026-12-20)**: `probe_clusters.cu` line 66 had a 3-argument test harness bug (`test_combo("112(16)+8(8)+8(4)+4(2)", 112, 16, 8, 8, 12, 2)`) that passed `12(2)` instead of `8(4)+4(2)`. Genuine 4-stream `atomicAdd` + unique-`%smid` verification (`probe_4grid_topo.cu`, `231,488 B` SMEM, `384T`) on **both `h100-nvl-vm-1` and `h100-sxm-1`** proved **`112(16)+8(8)+8(4)+4(2)` (`2x Side<2,2> + 2x Side<1,2>`) SERIALIZES (`NO`, `uniq_sm = 124/132` across all stream admission orders & static/dynamic cluster attributes)**, and even **`112(16)+8(8)+4(4)+8(2)` (`1x Side<2,2>`) SERIALIZES (`NO`, `uniq_sm = 128/132`)**, alongside `112(16)+16(8)+4(4/2)` (`uniq_sm=124`), `96(16)+24(8)+8(4)+4(2)` (`uniq_sm=124`), and `128(16)+4(4/2)` (`uniq_sm=116`). Once `7 x 16` occupies `{18^6, 16}` (leaving `{2^6, 0}`) and `1 x 8` (`Mid<4,2>`) occupies `GPC 0` (`8 -> 0`), **zero GPCs have `>= 4` free SMs**.
  - **Global L2-TMA Minimum Theorem**: Across all hardware-valid cluster partitions (`1 <= M*N <= 16`, 16-bit mcast mask) of `{18^6, 16, 8}`, `16(4x4) + 2(1x2) = 312 KiB/panel` (`9,216 KiB/tile` w/ `KREUSE=1`) strictly minimizes L2 bytes on every `18`-SM GPC (`12(4x3)+6(3x2) -> 328`, `9(3x3)+9(3x3) -> 336` & non-packable `maxClusters(9)=9`, `8+8+2 -> 408`), `16(4x4) = 224 KiB/panel` minimizes the `16`-SM GPC, and `8(4x2) = 160 KiB/panel` (`2,816 KiB/tile` vs `8(2x4) -> 3,200` or `2x4(2x2) -> 3,584`) minimizes the `8`-SM GPC (`112(16)+8(4)+12(2)` `noMid` is co-resident at `uniq_sm=132` but increases L2 traffic `+64 KiB/panel`). Moreover, live `%smid` L2 pointer-chase on `h100-nvl-vm-1` (`280–294 cyc` vs `371–372 cyc`) confirmed all `4` regular `Side<1,2>` pairs (`C0..C3`, `sm = 126..127, 128..129, 130..131, 124..125`) already land `100%` on `Mid`'s `uGPU_B` (only `tail4` `C5` `sm = 122..123`, reading disjoint rows `>= 8*steps`, lands on `uGPU_A`). Thus **`112(16) + 8(8) + 12(2)` (`Main<4,4> + Mid<4,2> + Side<1,2>`, `2,256 KiB/panel` = `66,560 KiB/tile`) is the unique global-minimum-L2-traffic co-resident cluster topology on `132`-SM GH100**.

## 12. Exact First-Moment Power-Graph Ceiling, `Dual-ParC4 + Par32-D4` (`G=4096`), & `embed -> L1` L2-Fusion Falsification (`neon-algo-math`, 2026-12-19)

### 12.1 Information-theoretic ceiling & exact 6-axis comparison (`W_1..W_4`, §9.3 weights)
For random `32,768`-bit rows (`mu = 16,384, sigma = 90.51`) under the §9.3 `132`-SM NVL degree-6 weights (`W01=32.37, W12=29.60, W23=31.56, W30=22.68, Wrot1=36.68, Wid=8.57`), a first-moment bound over all `4096!` embeddings yields a theoretical upper bound of **`-2.602 W`** (`-2.111 W` intra-quad $C_4$-factor bound + `-0.379 W` fixed-quad `ROT1+ID` 2-orientation bound). Replacing serial `4`-SM greedy `quad_fast + d4` (`G=2048` in `19b93bf`, `G=4096` `7.64 ms` dead-end) with GPU-native zero-sort **Dual-Potential Parallel 4-Cycle Packing (`Dual-ParC4`, exact LP dual potential `pot[u] = sum(top-3 alive)` with `alpha = 1.0`, `1:1:1:1` cycle score -> `11` rounds)** + **32-Chain Parallel $D_4$ (`Par32-D4`, `31` parallel steps + exact `32x32` closing match)** + **`bmma_dist_128x128_and_4096`** strictly dominates `19b93bf` on all 6 axes simultaneously (`dup=0, mis=0`):

| Method (`4`-layer real-seed mean) | `H01` (`32.37`) | `H12` (`29.60`) | `H23` (`31.56`) | `H30` (`22.68`) | `Hrot1` (`36.68`) | `Hid` (`8.57`) | Model `dW` | Standalone `make_model` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `e9f1d22` (`G=1024`) | `16,136` | `16,137` | `16,141` | `16,231` | `16,257` | `16,353` | `-1.912 W` | `1.29 ms` |
| `a4d828f`/`19b93bf` (`G=2048`) | `16,102` | `16,115` | `16,131` | `16,254` | `16,249` | `16,357` | `-2.058 W` | `2.53 ms` |
| Old serial `G=4096` (`QUAD_4096=2`) | `16,081` | `16,093` | `16,107` | `16,239` | `16,237` | `16,351` | `-2.192 W` | `5.71–7.64 ms` |
| `TPOW_PARC4=1` (`G=2048` Dual-ParC4+Par16D4) | `16,114` | `16,115` | `16,117` | `16,158` | `16,250` | `16,350` | `-2.179 W` | `1.84 ms` |
| **`TPOW_PARC4=2` (`G=4096` SYM Dual-ParC4+Par32D4)** | **`16,097.2`** | **`16,098.9`** | **`16,102.1`** | **`16,140.6`** | **`16,236.6`** | **`16,345.2`** | **`-2.312 W`** | **`2.14 ms`** |

- **`h100-sxm-1` 4-layer 64-SM iso-`1,980 MHz` ABBA (`sxm_iso_abba`)**: `TPOW_PARC4=2` vs Random measured **`-1.463 W` @ 64-SM (`2/2`: `-1.740, -1.185 W` -> `-3.02 W` scaled to `132`-SM)**.
- **Real `400 W` `h100-nvl-vm-1` (`8` Full-VNNI + `2` GPU-pure `2^22` ABBA pairs directly vs `19b93bf`)**: confirmed **`-0.26 W` mean `Pej` (`-0.51 W` `2/2` GPU-pure)**, **`+0.49 MHz` `SMm` (`7/8` Full-VNNI pairs)**, and **`+0.357 TOPS` med (`6/8` Full-VNNI pairs)**.

### 12.2 Exhaustive falsification of `embed -> L1` L2-resident `X_1` elimination (all 4 architectures — dead end)
Tested on real `400 W` `h100-nvl-vm-1` & `h100-sxm-1` across all 4 feasible architectures:
1. **Chunked `X_1_scratch` (`M = 16/24/32` chunks of `6,336/4,224/3,168` rows)**: `W_1 (16 MiB) + X_1_scratch (8..12 MiB/uGPU)` fits per-uGPU L2 (`30 MiB`), **but** Hopper L2 still writes back dirty `X_1_scratch` cachelines to HBM3 (`STG.E.WB` / `L2::evict_normal` never cancels writebacks without `discard`, and `discard.global.L2` is slower than HBM3), while splitting `L1` into `16..32` sub-launches adds wave-tail & barrier overhead that exceeds the `~0.56%` `X_1` HBM3 read budget.
2. **Co-resident `embed + L1` producer/consumer on `4`-SM / `8`-SM split**: Standalone SM-to-L2 microbench proved Hopper's per-SM L2 write port is capped at **`32.0 B/cyc/SM`** (`132 SMs × 32 B/cyc` saturates HBM3, but `4 SMs` cap at `~200 GB/s`, so `4`-SM `embed` takes `> 44 ms` — confirming §5).
3. **Inline `PRG + embed` inside `L1` (`v1..v3b`, recomputing `X_1` on the fly inside `L1` producer/consumer warps)**: `X_1` is consumed `16×` across `N`-tiles (`4,096 / 256`), so inline `embed` multiplies `W_0` GEMM + SHA-256 PRG work by `16×` (or `2×` with `2x8` cluster multicast), adding `+22..+40%` SM ALU/WGMMA power that swamps the `-0.56%` HBM3 read savings.
4. **Pre-generated `X_0` (`V4`/`V5`)**: Only removes SHA-256 PRG (`< 0.1 ms/bundle`) while adding `101 MiB` HBM3 read+write round-trip — strictly negative ROI. **Do NOT re-test `embed -> L1` fusion.**

## 13. Exact `±0.15 W` Piece-by-Piece Decomposition of `hidden<>`, the `e_L2 = 3.33× e_SMEM` Law, & GH100 Split-`uGPU` Co-Located `4×4` Architecture (`carbon-30w-forensics`, 2026-12-20)

### 13.1 Exact additive subsystem decomposition (`A0` pure-SMEM `3WG 192×256` -> `A8` full `586c414` `H0`)
Measured on both **`400 W` `h100-nvl-vm-1`** (`60 MiB` L2, `1,785.0 MHz` uncapped `64`-SM boost) and **`700 W` `h100-sxm-1`** (`50 MiB` L2, `1,980.0 MHz` uncapped `64`-SM boost) via zero-spill (`STACK:0 LOCAL:0`, `32× IGMMA` verified in SASS across all modes) edge-synchronized GSP `TotalEnergyConsumption` mJ integration (`32`-grid `cudaGraphExec_t` replay over genuine `9`-slot `6.96 GiB` `act_ring` + `Dual-ParC4` `SW32` `W`):

| Step / Subsystem Added | NVL `64`-SM Iso-`1,785 MHz` (`ΔW` T-corr / `ΔmJ/grid` T-corr) | SXM `64`-SM Iso-`1,980 MHz` (`ΔW` T-corr) | NVL `132`-SM `400 W`-Cap `TOPS` (`ΔTOPS`) | NVL `132`-SM `f_eff` (`NVML MHz`) | NVL `132`-SM `cyc/tile` (`TC_util`) | Share of `229.5 TOPS` Gap |
|---|---:|---:|---:|---:|---:|---:|
| **`A0`: Pure-SMEM `3WG 192×256` `wgmma` (`ParC4 W`)** | `294.2 W` (`1,153.1 mJ` base) | `451.9 W` (`1,561.6 mJ` base) | **`1,490.76 T`** (`Rand W`: `1,480.21 T`) | `1,386.9` (`1,522.5`) | `49,448.5` (`99.40%`) | Baseline (`ParC4` saves `+10.55 T` in WGMMA) |
| **`+ W` TMA `2×8` L2->SMEM (`16 MiB` L2 `ParC4 W`, `KREUSE=1`, `A3 - A0`)** | **`+27.9 W` / `+115.5 mJ`** | **`+42.5 W`** | **`1,374.90 T` (`-115.86 T`)** | `1,276.5` (`1,396.9`) | `49,345.3` (`99.61%`) | **`50.5%`** (`896 KiB` SMEM + `448 KiB` L2/CTA) |
| **`+ X` TMA `2×8` L2->SMEM Wire (`6 MiB` L2 hit, `0` HBM3, `A4 - A3`)** | **`+11.3 W` / `+52.6 mJ`** | **`+21.7 W`** | **`1,343.90 T` (`-31.00 T`)** | `1,250.6` (`1,355.6`) | `49,458.5` (`99.38%`) | **`13.5%`** (`768 KiB` SMEM + `96 KiB` L2/CTA) |
| **`+ X` HBM3 `792 MiB` Streaming Read (`A5 - A4`)** | **`+12.0 W` / `+49.2 mJ`** | **`+15.4 W`** | **`1,309.53 T` (`-34.37 T`)** | `1,216.5` (`1,320.0`) | `49,373.6` (`99.55%`) | **`15.0%`** (`792 MiB` HBM3 read + split-uGPU X-bar) |
| **`+ q(c,b)` Epilogue ALU + `32× LDS.64` + `96× PRMT` (`A6 - A5`, no `STG`)** | **`+3.2 W` / `+18.3 mJ`** | **`+1.0 W`** | **`1,293.77 T` (`-15.76 T`)** | `1,213.4` (`1,314.4`) | `49,846.3` (`98.61%`) | **`6.9%`** (`+473 cyc` `-0.95%` IPC = `-12 T`, ALU = `-3.8 T`) |
| **`+ Y` SM->L2 Store Path (`8× STG.128` to `6 MiB` L2, `A7 - A6`)** | **`+2.6 W` / `+15.5 mJ`** | **`+5.9 W`** | **`1,280.68 T` (`-13.09 T`)** | `1,200.1` (`1,290.0`) | `49,804.1` (`98.69%`) | **`5.7%`** (`48 KiB/tile` SM LSU -> L2 crossbar) |
| **`+ Y` HBM3 `792 MiB` Streaming Write (`STG.E.NA.128`, `A8 - A7`)** | **`+1.7 W` / `+4.0 mJ`** | **`+10.0 W`** | **`1,261.30 T` (`-19.38 T`)** | `1,183.6` (`1,276.9`) | `49,877.8` (`98.54%`) | **`8.4%`** (`792 MiB` HBM3 DRAM write + `createpolicy`) |
| **TOTAL `A0 -> A8_FULL_H0` (`586c414`)** | **`+58.7 W` @ `64`-SM (`~+80 W` iso-f @ `132`-SM)** | **`+96.4 W` @ `64`-SM** | **`1,490.76 -> 1,261.30 T` (`-229.46 T`)** | `-203.3 MHz` `f_eff` | `+429.3 cyc` (`-0.86%`) | **`100.0%`** (`A10` `L4+head` = `1,267.15 T`, `50,725 cyc`) |

- **Fundamental `2×2` L2 vs SMEM Multicast Energy Law (`e_L2 = 3.33× e_SMEM`, overturning §3's zero-L2-read-cost assumption)**:
  - Per tile on `2×8` (`KREUSE=1`: `14` `W` stages, `16` `X` stages): `A3 - A0` (`W` TMA) moves **`896 KiB` SMEM write + `448 KiB` L2 read = `115.5 mJ`** (`64`-SM NVL), whereas `A4 - A3` (`X` TMA L2-hit) moves **`768 KiB` SMEM write + `96 KiB` L2 read = `52.6 mJ`**.
  - Solving the `2×2` linear system yields **`e_L2 = 0.1611 mJ/(KiB/tile)` vs `e_SMEM = 0.0483 mJ/(KiB/tile)` (`e_L2 / e_SMEM = 3.33×`)**! Thus **`62.5%` (`72.2 mJ` / `115.5 mJ`)** of `W` TMA energy (`50.5%` of the entire `229.5 TOPS` gap!) is **L2 cache-slice read + L2->GPC crossbar energy**, NOT DSMEM multicast write energy!

### 13.2 Discovery of the GH100 Split-`uGPU` (`2 × 30 MiB` L2) Cross-Die X-Bar Bug & Co-Located `4×4` Breakthrough
- **Bimodal `8×8` Cluster-to-Cluster L2 Pointer-Chase Matrix (`8 MiB` random 128B-line cycle, `0 / 2,640` CWD GPC drift over `20` graph launches)**:
  - **Same-`uGPU` L2 hit**: **`286.0` cycles** (`280–294` cyc on both `h100-nvl-vm-1` and `h100-sxm-1`).
  - **Cross-`uGPU` L2 X-Bar hop**: **`371.1` cycles** (`370–384` cyc, **`+85.1` cycles = `+30%` cross-die interconnect penalty**).
  - **Topological Theorem for `132`-SM GH100**: Because GH100 splits `8` physical GPCs `4 + 4` across two `uGPU`s (`2 × 30 MiB` L2 on NVL, `2 × 25 MiB` on SXM) and `7` GPCs have `>= 16` SMs while `1` floorswept GPC (`GPC 0`) has `< 16` SMs (`>= 8` SMs), the `7` `16`-CTA `Main` clusters ALWAYS partition `4` on `uGPU_A` (remote from `Mid`) and `3` on `uGPU_B` (sharing `Mid M0`'s uGPU, plus `Side S0..S3` `blockIdx.x 0..7` at `280–293` cyc!).
  - **The Bug in `586c414`**: On `h100-nvl-vm-1` and `h100-sxm-1`, `uGPU_A` hosts `{C0, C1, C2, C6}` and `uGPU_B` hosts `Mid M0 + {C3, C4, C5}`. `586c414`'s naive `band = cid / 2` split **Band 1 (`C2` on `uGPU_A`, `C3` on `uGPU_B`)** AND **Band 3 (`C6` on `uGPU_A`, `Mid + Side[0..7]` on `uGPU_B`)** across opposite `uGPU`s — dragging `50%` of all `X` activations (`396 MiB/layer = 528 GiB/trial`) and `50%` of `L4+head` `S.part` `UBLKRED` reductions across the `371`-cycle cross-die X-bar!
- **Why Naive `7×(4×4)` Failed in R18 (`c017526d`) vs Why `uGPU`-Co-Located `Main<4,4> + Mid<4,2> + Side<1,2>` (`TPOW_UGPU_LOCAL=1, TPOW_MAIN_4X4=1`) Wins `+4.1 TOPS` NVL / `+11.2 TOPS` SXM**:
  1. Without `uGPU` co-location (R18 `c017526d`), `4×4` placed clusters reading the same `X` strip on **different `uGPU`s**, doubling HBM3 `X` reads (`792 -> 1,584 MiB/layer`).
  2. **With die-adaptive `discover_ugpu_cluster_map()` (`TPOW_UGPU_LOCAL=1`, `< 4 ms` in `tpow_init`, `0` extra `cudaMalloc`)**: all `4` `4×4` clusters of `band4 = 0` (`lcid 0..3`, `rows 8*it + 0..3`, `ph = 0`) sit `100%` on `uGPU_A`, and all `3` `4×4` clusters (`lcid 4..6`) + `Mid<4,2>` + `Side<1,2>[0..7]` of `band4 = 1` (`rows 8*it + 4..7`, `ph = 16`) sit `100%` on `uGPU_B`!
  3. Because all clusters within each `uGPU` share the same `K`-phase (`ph = 0` on `uGPU_A`, `ph = 16` on `uGPU_B`), their active per-stage `X` working set is only `192 KiB/uGPU` (`<< 14 MiB/uGPU` non-`W` L2 capacity on NVL and `9 MiB/uGPU` on SXM), giving **`100%` intra-`uGPU` L2 hit on `X` (`0` extra HBM3 reads, `0` cross-`uGPU` X-bar hops)** while **halving `W` L2 reads (`448 -> 224 KiB/tile/CTA`, `-50%` of the `e_L2 = 3.33× e_SMEM` bucket; total L2->GPC TMA bytes `544 -> 416 KiB/tile/CTA`, `-23.5%`)**, unifying `Main<4,4>` `X` TMA into `1 × 12 KiB` (`kPerPanel = 2`), and cutting `Side<1,2>` registers from `168 -> 161/163`!

### 13.3 Architectural probes falsified in the `30 W` forensics sweep (do NOT re-test)
- **`TPOW_KREUSE=0` (`B7`)**: `-10.62 TOPS` NVL / `-9.71 TOPS` SXM (confirms current `t^14` `KREUSE=1` already delivers `+10.6 TOPS`).
- **Full monotonic `31 -> 0` `K`-loop reversal (`B8`, reversing inner `i = 1 -> 0` on odd tiles)**: `-2.05 TOPS` NVL / `-2.06 TOPS` SXM (`+14..+178 cyc` descriptor address overhead; zero L2 `W` gain because `16 MiB` `W` is already `100%` L2-resident).
- **Phase stagger changes `PHASE_0404` (`B4`), `PHASE_ZERO` (`B5`), `HALF_PH_SHIFT` (`B6`) on `2×8`**: `-0.97` to `-2.28 TOPS` NVL.
- **`TPOW_X_HINT=1` (`L2::evict_normal` on `half=0`, `B2`/`B3`)**: `-3.28` to `-5.42 TOPS` NVL (`+63..+104 cyc` `W` L2 eviction).
- **`2×8` `X` TMA `kPerPanel=2` (`B10`, `2 × 12 KiB` on half of `N=8` CTAs) & `kPerPanel=1` (`B11`, `2 × 24 KiB` on 2 of 8 CTAs)**: `-3.49 TOPS` NVL (`B10`) and `-3.46 TOPS` / `+119 cyc` SXM (`B11` cluster-column L2 port imbalance).
- **Single-cluster row-owner `half=0->1` snake (`B14`, trading `reuse_w` for `reuse_x`)**: `+2.44 W` / `+393 cyc` SXM (`96 KiB` `reuse_x` < `128 KiB` `reuse_w`, and breaks stationary-`W` column ownership).
- **`BAR.SYNC 4, 384` early `WG0` release (`C3`, `C4`, `C6`)**: `-15.4` to `-18.1 TOPS` NVL (`+650 cyc` 3-WG lockstep serialization).
- **Remapping `Side<1,2>` pairs (`c_side_lcid`, `C2`)**: `-3.93 TOPS` (`+94 cyc`) vs unremapped `Side` because CWD already places `Side S0..S3` (`blockIdx.x 0..7`) `100%` on `Mid`'s `uGPU_B` (`280–293` cyc)!

## 14. Exact `3b2bfbb` (`Main<4,4>`) `H0` Epilogue Decomposition & `STS.128 + 1D UTMASTG` (`cp.async.bulk.global.shared::cta`) vs `STG.E.NA.128` Falsification (`carbon-h0-utma-epi`, 2026-12-20)

### 14.1 Stage-0A/0B `64`-SM Iso-Clock (`mJ/grid`) & `132`-SM `400 W` NVL / `700 W` SXM Silicon Table
Measured atop exact `3b2bfbb` (`uGPU`-co-located `Main<4,4>(112) + Mid<4,2>(8) + Side<1,2>(12)`, `BLOCK384`, `TPOW_GPR_KOFF=1`, `TPOW_ASYM_REL=1`, `Dual-ParC4 SW32 W`, `9`-slot `6.96 GiB` `act_ring`, `32`-grid `cudaGraphExec_t` replay, `CUDA 13.4.92`, `0 / 51,904,512` `uint4` diffs across all `792 MiB` incl. `Side` `tail4`, `STACK:0 LOCAL:0` across all 51 device kernels):

| Mode (`Main<4,4>` / `Mid<4,2>` / `Side<1,2>` Regs) | NVL `64`-SM Iso-`1,695 MHz` (`ΔW` / `ΔmJ/grid` / `Δcyc`) | SXM `64`-SM Iso-`1,953 MHz` (`ΔW` / `ΔmJ/grid` / `Δcyc`) | NVL `132`-SM `400 W`-Cap (`TOPS` / `ΔTOPS` / `Δcyc`) | SXM `132`-SM `700 W` (`TOPS` / `ΔTOPS` / `Δcyc`) | CTA-0 `W0` `epi_cyc` (`tile_cyc` NVL) |
|---|---:|---:|---:|---:|---:|
| **`E0_BASE_3B2BFBB` (`STG.E.NA.128`, `157/159/162`)** | `361.17 W` / `1,436.08 mJ` / `52,605.4` | `497.84 W` / `1,734.98 mJ` / `53,170.8` | **`1,294.31 T`** (`0.00 T` / `49,767.4`) | **`1,744.87 T`** (`0.00 T` / `49,843.8`) | `1,225.0` (`49,708.0`) |
| **`A5_NO_EPI_FLOOR` (no `q(c,b)`, no `STG`, `154`)** | **`-14.21 W` / `-60.53 mJ`** / `-155.3` | **`-19.78 W` / `-75.04 mJ`** / `-194.4` | **`1,338.34 T` (`+43.61 T`** / `-292.0`) | **`1,781.11 T` (`+33.84 T`** / `-245.9`) | `56.3` (`49,158.1` = `99.99%` TC) |
| **`A6_EPI_ALU_NOSTG` (`q(c,b)+LDS.64`, no `STG`, `155`)** | **`-10.82 W` / `-42.89 mJ`** / `+6.3` | **`-14.23 W` / `-55.65 mJ`** / `-191.5` | **`1,321.50 T` (`+27.19 T`** / `+47.5`) | **`1,765.00 T` (`+21.56 T`** / `-74.9`) | `801.1` (`49,874.1`) |
| **`E1_UTMA_IMM_8Kx2` (`STS.128 + 2×8K UTMASTG EF`, `161`)** | `-0.88 W` / **`+37.47 mJ` / `+1,371.3`** | `-2.79 W` / **`+37.11 mJ` / `+1,322.3`** | **`1,269.19 T` (`-24.28 T` / `+1,216.6`)** | **`1,714.87 T` (`-30.00 T` / `+1,211.7`)** | `2,348.9` (`50,552.8`) |
| **`E2_UTMA_DEFER_8Kx2` (`WG1/WG2` defer behind `t=0`, `160`)** | `-0.75 W` / **`+29.68 mJ` / `+1,200.4`** | `+0.45 W` / **`+41.83 mJ` / `+1,230.6`** | **`1,279.58 T` (`-13.74 T` / `+1,042.9`)** | **`1,716.81 T` (`-27.46 T` / `+1,061.9`)** | `2,464.5` (`50,422.8`) |
| **`E3A_UTMA_PING8K` (`g=0..1 -> 8K || g=2..3 -> 8K`, `165`)** | `-0.27 W` / **`+25.40 mJ` / `+972.3`** | `-2.69 W` / **`+20.64 mJ` / `+919.9`** | **`1,279.96 T` (`-11.35 T` / `+932.5`)** | **`1,722.33 T` (`-16.19 T` / `+907.2`)** | `2,233.2` (`50,770.7`) |
| **`E3B_UTMA_NOHINT` (`2×8K UTMASTG`, no L2 hint, `161`)** | `+0.80 W` / **`+41.63 mJ` / `+1,308.9`** | `-0.26 W` / **`+45.62 mJ` / `+1,331.9`** | **`1,248.03 T` (`-41.55 T` / `+1,269.2`)** | **`1,701.50 T` (`-38.55 T` / `+1,284.3`)** | — (`W` L2 eviction!) |
| **`E3C_UTMA_WARP1K` (`4×1K/warp`, no intra `bar.sync`, `167`)** | `-0.54 W` / **`+26.37 mJ` / `+1,042.8`** | `+0.70 W` / **`+35.99 mJ` / `+1,010.5`** | **`1,276.72 T` (`-13.28 T` / `+912.8`)** | **`1,712.27 T` (`-27.08 T` / `+933.2`)** | — |
| **`E4_STG_CS` (`st.global.cs.v4.u32`, `3p`, `156/157/161`)** | `+0.48 W` / **`+1.55 mJ`** / `-12.2` | `-0.26 W` / `-3.35 mJ` / `-74.9` | **`1,287.85 T` (`-1.49 T` `0/3` / `+30.3`)** | `1,741.09 T` (`-0.63 T` `1/3` / `-30.9`) | — |
| **`E6_EPI_YPOL1` (`1×` epilogue-local `createpolicy`, `157`)** | `-0.01 W` / `-0.01 mJ` / `+0.8` | `-0.03 W` / `-0.13 mJ` / `+0.9` | `1,289.41 T` (`+0.24 T` `2/3` — **SASS identical**) | `1,742.87 T` (`+0.61 T` `1/3` — **SASS identical**) | Byte-identical `desc[UR24]` |
| **`E7A_EARLY_T1_WG0` (`WG0` `t=1` TMA pre-epi, `157`)** | `+2.68 W` / **`+58.99 mJ` / `+1,768.4`** | `+2.94 W` / **`+58.99 mJ` / `+1,491.5`** | **`1,247.96 T` (`-40.24 T` / `+1,660.5`)** | **`1,681.28 T` (`-56.11 T` / `+1,173.7`)** | `875.2` (`51,543.0`) |
| **`E7B_EARLY_T1_WG2` (`WG2` `t=1` TMA post-epi, `160`)** | `-0.95 W` / **`+23.97 mJ` / `+1,022.7`** | `-1.32 W` / **`+28.90 mJ` / `+1,021.9`** | **`1,277.84 T` (`-9.93 T` / `+867.7`)** | **`1,718.53 T` (`-23.71 T` / `+935.8`)** | `1,138.3` (`50,996.7`) |
| **`R1_SPLITI` (`p[16]` per `(g,i)`, `4p` Stage-0B, `157`)** | **`+9.51 W` / `+37.51 mJ`** / `-6.7` | `-0.17 W` / `-0.94 mJ` / `-1.3` | **`1,296.84 T` (`-0.31 T` `1/4`, `+1.66 W`)** | `1,753.79 T` (`+1.73 T` `2/4`, `+7.30 W`) | `1,269.0` (`49,704.4`) |
| **`R2_HALFFNC_SWP8` (`g==1 WARPSYNC` + `SWP8`, `4p`, `155`)** | **`+9.61 W` / `+42.48 mJ` / `+152.3`** | `-0.30 W` / `+2.90 mJ` / `+118.8` | **`1,291.34 T` (`-2.95 T` `0/4` / `+155.3`)** | **`1,741.67 T` (`-7.56 T` `0/4` / `+169.7`)** | Smooth `STG`, `+155 cyc` |
| **`R3_HALFFNC_PF4` (`g==1 WARPSYNC` + `PF4`, `4p`, `157`)** | `+2.37 W` / `+15.46 mJ` / `+221.0` | `-0.58 W` / `+5.00 mJ` / `+213.3` | **`1,288.57 T` (`-5.21 T` `0/4` / `+234.9`)** | **`1,741.58 T` (`-7.11 T` `0/4` / `+223.9`)** | `4+4` `STG`, `+235 cyc` |

### 14.2 Hopper Silicon Laws Proved by the `UTMASTG` vs `STG.E.NA.128` Closure (Do NOT Re-Test)
1. **Why `STG.E.NA.128` (`L1::no_allocate.L2::evict_first`) Strictly Dominates `STS.128 + 1D UTMASTG` on `H0` (`-25.4` to `-41.6 mJ/grid` cooler, `+11.4` to `+41.6 TOPS` faster)**:
   - *Data-path energy*: `STG.E.NA.128` streams `48 KiB/tile` directly from GPRs through the LSU non-allocating store-coalescer FIFO to L2 -> HBM3 (`0 KiB` SMEM traffic). `STS.128 + UTMASTG` adds a full `48 KiB` SMEM write + `48 KiB` SMEM read (`96 KiB/tile × 0.0483 mJ/KiB = +4.64 mJ/grid` dynamic SMEM energy) before traversing the exact same GPC->L2->HBM3 write path, plus `+20.8..+32.8 mJ/grid` static leakage from `+972..+1,371 cyc/tile` dilation (`+25.4..+37.5 mJ/grid` measured at `64`-SM iso-clock).
   - *SMEM bank & single-TMA-engine contention*: While `WG0` and `WG1` execute `epilogue`, `WG2` and `WG1` are already executing `iter+1, t=0` `IGMMA` (saturating SMEM read ports at `128 B/cyc/SM`) and `iter+1, t=0/1` cluster multicast TMAs (saturating the SM's single TMA engine). Staging `48 KiB` through Stage-1 SMEM + `UTMASTG` collides directly with `t=0` `IGMMA` SMEM reads and incoming TMAs (`W0 epi_cyc` jumps `1,225 -> 2,233..2,465 cyc`), whereas `STG.E.NA.128` drains on the physically orthogonal LSU store pipe (`0` cycle penalty over `A6_EPI_ALU_NOSTG`).
2. **Why `createpolicy` Hoisting (`E6_EPI_YPOL1`) Is Already Zero-Cost in `3b2bfbb`**: `cuobjdump -sass` (`CUDA 13.4.92`) confirms all `8` constant `1.0` `createpolicy.fractional.L2::evict_first.b64` calls in `epilogue()` are already hoisted by `ptxas` into a single `ULDC.64 UR24, c[0x0][0x228]` (`desc[UR24]` on all `8` `STG.E.NA.128`s, `0` runtime `CREP` instructions). (Global `TPOW_POL_HOIST=1` only hurt earlier on `2×8` because it altered `H1` `bsm_lo` and mainloop register allocation.)
3. **Why Early `(iter+1, t=1)` TMA Issue (`E7A/E7B`) & `WARPSYNC` Store Pacing (`R1..R3`) Regress**: Pre-epilogue `WG0` `wait_empty(empty[1])` (`E7A`) stalls `WG0` on cluster-peer skew before `WG0`'s epilogue (`+1,661 cyc/tile`); post-epilogue `WG2` `issue_tile(t=1)` (`E7B`) cuts `W2 wait_t1` `1,804 -> 215 cyc` but congests `(iter+1, t=0)` TMA + `STG.E.NA.128` (`+868 cyc/tile`); and `WARPSYNC.ALL` store-pacing fences (`R2/R3`) block out-of-order `LDS.64`/`IMAD` latency hiding across `g=1 -> g=2` (`+155..+235 cyc/tile`, `-3.0..-5.2 TOPS` NVL).

## 15. Split-`uGPU` Pipelined `L1 || L2` & `L3 || L4+head` Dataflow — Eliminating `50%` of Activation HBM3 Traffic Without `W_a + W_b` L2 Thrash (`neon-ugpu-pipeline`, 2026-12-20, atop `3b2bfbb`)

### 15.1 Physical Mechanism & Why Earlier `fuse_l12` Failed While Split-`uGPU` Wins `+8.4..+8.5 TOPS` (`+22.8..+24.4 MHz`, `-0.44..-0.59 W Pss`)
- **Why §4 `fuse_l12` failed (`-3.83%`, `-45 MHz`)**: Running both `L1` and `L2` on all `132` SMs forces `W1 + W2 = 32 MiB > 30 MiB` per-`uGPU` L2 half -> continuous L2 weight thrash back to HBM3.
- **How Split-`uGPU` Pipelining Breaks the `30 MiB` Wall**:
  1. **Exact `66 : 66` Die-Adaptive `uGPU` Partition (`discover_ugpu_cluster_map()` extended to all `6` `Side<1,2>` pairs)**:
     - On `132`-SM GH100 (`7 × Main<4,4> + 1 × Mid<4,2> + 6 × Side<1,2>`), `uGPU_A` (`30 MiB` NVL / `25 MiB` SXM L2) holds `4 × Main<4,4>` (`64` SMs) + `1 × Side<1,2>` (`Sup_uA`, `2` SMs) = **`66` SMs**, and `uGPU_B` (`30 MiB` / `25 MiB` L2) holds `3 × Main<4,4>` (`48` SMs) + `1 × Mid<4,2>` (`8` SMs) + `4 × Side<1,2>` (`SideReg_uB`, `8` SMs) + `1 × Side<1,2>` (`Sup_uB`, `2` SMs) = **`66` SMs**.
     - `discover_ugpu_cluster_map()` probes all `7` `Main<4,4>` clusters AND all `6` `Side<1,2>` pairs against `Mid`'s `uGPU_B` (`gap = 79.7 cyc` on NVL: `uGPU_B = 279.3..293.3 cyc`, `uGPU_A = 370.6..373.0 cyc`, `thresh = 330.7 cyc`) and activates `S.use_ugpu_pipe = true` ONLY when `main_A == 4 && main_B == 3 && side_B == 5 && side_A == 1` (`|slat - thresh| > 12.5 cyc`) and `cudaOccupancyMaxActiveClusters >= 7` for both pipeline kernels (clean sequential `3b2bfbb` fallback otherwise).
  2. **Zero Weight Thrash (`16 MiB < 30 MiB` in Each `uGPU` Half)**: Because Hopper caches `W` locally in the requesting `uGPU`'s `30 MiB` L2 partition (§13.2), `uGPU_A` holds **only `W1` (`16 MiB`)** (or `W4` in `L3||L4+head`) and `uGPU_B` holds **only `W2` (`16 MiB`)** (or `W3`), leaving `14 MiB` free per `uGPU` on NVL (`9 MiB` on SXM).
  3. **In-Place `2`-Slot `6.0 MiB + 1.5 MiB` `STG.NA.EF` L2 Ring (`-512 GiB/trial` HBM3 Elimination)**:
     - Producer streams `Y1` (or `Y3`) via `STG.E.NA.128` with `L2::evict_first` (`STG.NA.EF`) into a `2`-slot `6.0 MiB` `ring_main` (`4` `BLOCK384` row-blocks) + `1.5 MiB` `ring_sup` (`1` `BLOCK384` row-block), overwriting the same physical L2 cachelines every `2` steps so dirty writebacks are absorbed in L2 without evicting `evict_last` weights (`16 MiB`).
     - Consumer reads `X2` (or `X4`) directly from the L2 ring with `L2::evict_first` (eliminating `100%` of `Y1`/`X2` and `Y3`/`X4` HBM3 traffic = `50%` of all hidden-layer activation HBM3 traffic, `-512 GiB/trial`), and writes `Y2` in-place into `S.act[0]` ring slot `(g == 0 ? n_grids : g - 1)`.
  4. **Zero-Stall Synchronization & Natural `di/dt` Stagger**:
     - Deferred per-WG `prod_done[iter - 1]` atomic release at `t == 2` (hidden behind `t == 2` WGMMA, zero extra barriers at epilogue end).
     - WGMMA-hidden `ld.acquire.gpu` acquire at `t == 13` (WG0 elected thread only, hidden behind `t == 13` WGMMA).
     - `t == 15` `wait_stage(ready[1]) -> cons_done[iter] release -> issue(iter + 1, 0)`.
     - `TPOW_PIPE_PHASE_CYC = 20000u` (`~0.35`-strip consumer phase offset at `it == 0`), keeping `uGPU_A` and `uGPU_B` naturally out-of-phase (smoothing board current draw for live-Yukon `355 W` EDP, unlike tight global lockstep).
  5. **Why `TPOW_PIPE_L34_SWAP=1` (`L3@uGPU_B || L4+head@uGPU_A`) Dominates `L3@uGPU_A || L4+head@uGPU_B`**:
     - `L4+head` is naturally `+1.9%` (`+1.18 ms/bundle` on SXM) heavier per tile than `L3` (`RS-WGMMA + W5 + UBLKRED`).
     - Putting `L4+head` on `uGPU_A`'s homogeneous `4 × Main<4,4>` (`64` SMs, `4×` W multicast, zero `SideReg`) removes `SideReg`'s `4×` W TMA traffic from the critical path while placing `SideReg` on `L3` (`uGPU_B`), which already has `1.2 ms/bundle` of slack — gaining **`+0.9 TOPS` on `400 W` NVL** and **`+6.2 TOPS` (`-0.26 ms/bundle`) on `700 W` SXM**, AND enabling compile-time `uGPU_A => is_sup` pruning on `M == 1`.

### 15.2 Stage-0 Standalone Silicon Probe & Production Per-Role `%globaltimer` Anatomy
- **Stage-0 `400 W` NVL / `700 W` SXM Microbench (`stage0_v3sync.cu`, `L1||L2` vs sequential `L1+L2`)**:
  - `V3_HIDE_R2_EF` (`6.0 MiB` `2`-slot `STG.NA.EF` ring + `1.5 MiB` sup ring): **`+10.81 TOPS (2/2), +15.63 MHz, -2.90 mJ/TOP`** on `400 W` NVL (`R2` beat `R3 9 MiB` by `+1.1 T` and `STG.NA.EF` beat `STG.WB` by `+4.7 T`); **`-7.28 W / -4.15 mJ/TOP`** on `700 W` SXM.
- **Per-Role `%globaltimer` Profile (`prof_swap`, `1` bundle = `2,048` steps/SM)**:
  - **`700 W` `h100-sxm-1` (`1,980 MHz`)**: `L1||L2` = `61.583 ms` (`Main_uA 61.309`, `Main/Mid/SideReg_uB 61.347`, `Sup_uA 61.317`, `Sup_uB 61.583 [+0.236 ms 8-step startup drain]`); `L3@B||L4@A` = `62.724 ms` (`Main_uA[L4] 62.530`, `Main/Mid/SideReg_uB[L3] 62.472`, `Sup_uB[L3] 62.451`, `Sup_uA[L4] 62.724 [+0.195 ms drain]`). `L3@A||L4@B` was `62.987 ms` (`+0.263 ms` slower, `SideReg_uB[L4]` bottleneck at `62.799 ms`).
  - **Exact Accounting of `-0.010..-0.011` `dEff`**: `0.80%` from `max(L3, L4+head)` vs `avg(L3, L4+head)` (`L4+head` is `+3.2%` heavier than `L3` -> `62.53 ms` vs `61.31 ms`, while `L3` sleeps on `cons_done`, transferring power headroom to `L4+head` on `400 W` NVL!) + `0.30%` from `Sup`'s `8`-step startup drain (`0.133 ms` `L1||L2` + `0.252 ms` `L3||L4` on NVL). On `400 W` NVL, the **`+22.8..+24.4 MHz` (`+1.84%`) clock jump** from `-512 GiB/trial` HBM3 elimination overwhelms the `-1.0%` `dEff`, netting **`+8.4..+8.5 TOPS` (`-48 ms/trial`)**.
- **Register-Allocation Law for Pipeline Kernels (`STACK:0 LOCAL:0`)**:
  - Never put `TPOW_SHFL_DESC` (`axq/bwq`) in `hidden_pipe_l12`/`hidden_pipe_l34` (`STACK:312..360`), never wrap `L3`/`L4` in `[&]` lambdas (`STACK:248`), compute `y_base_e = c_pipe.ring_main + (is_sup_e ? kPipeRingMainBytes : 0ull)` to prevent `ptxas` predicated `ULDC` hoisting spills, and keep `M==1` `pol_ef_h`/`pol_el_h` hoisted only inside `L4` (`l12<4,4/4,2/1,2> = REG:159/157/160`, `l34<4,4/4,2/1,2> = REG:166/158/166`, all `STACK:0 LOCAL:0`).

### 15.3 Pipeline Micro-Optimizations Falsified on `400 W` NVL (Do NOT Re-Test)
- **`TPOW_PIPE_T15_OVERLAP=1` + `TPOW_PIPE_SUP_STEAL=1` (`Main` `+1` step stealing last `4` `Sup` rows) + `TPOW_PIPE_SPIN_NS > 0`**: Combined lost `-1.98..-3.16 TOPS (0/2)` (`l12<4,4>` `REG:159 -> 168`, `-1.7..-2.7 MHz`); isolated retry-only `nanosleep.u32` (`64/128/256/512 ns`) went `-2.169 (0/2)`, `-0.966 (0/2)`, `+0.312 (1/2, dSMm -2.40)`, `-0.823 (0/2)` (`l34<4,4>` `REG:166 -> 168`).
- **`TPOW_PIPE_PHASE_CYC = 0` & `40000`**: Lost **`-1.110 TOPS (0/2)`** (`0`) and **`-0.713 TOPS (0/2)`** (`40000`) vs `20000u` — confirming `20k`-cycle (`~0.35`-strip) consumer stagger is optimal.
- **`TPOW_LAYER_BATCH_K = {10, 12, 16}` atop Split-`uGPU` Pipeline**: `K=10` `-10.397 TOPS (0/2, -14.37 MHz)`, `K=12` `-16.412 TOPS (0/2, -19.54 MHz)`, `K=16` `+0.561 TOPS (1/2, dSMm -1.06 MHz 0/2)`. Keep `K=8`.

### 15.4 Recovering Split-`uGPU` Efficiency (`dEff = +0.00547..+0.00573`, `+3.25..+4.09 TOPS`, `dPss <= 0, dPej <= 0`) (`neon-pipe-v2`, 2026-12-20, atop `836a546`)
1. **Why `TPOW_HEAD_REDG=1` Flips from Negative (Sequential `3b2bfbb`) to Huge Positive (Split-`uGPU` `836a546`) — The `4×` `L4+head` Leverage Law**:
   - In sequential `3b2bfbb`, `L4+head` ran on all `132` SMs for `25%` of total runtime: `REDG=1` fired `132`-SM simultaneous L2 atomic bursts (`+0.40 W` EDP spike) to accelerate only `25%` of wall time.
   - In split-`uGPU` `L3@uGPU_B || L4+head@uGPU_A`, `L4+head` runs on only **`66` SMs (`0.5×` simultaneous `REDG` current)** while setting the critical path for **`50%` of total runtime (`2×` time leverage -> `4×` speed/watt leverage)**! Eliminating `UBLK_DEFER`'s `~1,300`-cyc stage-1 hold and TMA contention simultaneously frees `L4+head` to adopt **`TPOW_PIPE_W5_TMA=1`** (`1× 8 KiB cp.async.bulk` replacing `512× cp.async.ca + 2× BAR.SYNC + 64× prefetch.L1`, `-2` GPRs `l34<4,4>=165`, `+0.91 T / -0.15 W Pss / -1.74 W Pej` over `W5_TMA=0`).
2. **Uniform `16 × 6` `REDG` Pacing (`TPOW_HEAD_MOV_SPLIT = 32`, `kSplit = 96`)**:
   - Sweeping `TPOW_HEAD_MOV_SPLIT` across `{80, 64, 48, 32, 16, 0}` proved a crisp concave peak at **`32`**: `Window 1` (`32` `next[i]=kOffset` refills) completes strictly inside the `512`-cycle `1×8` RS-WGMMA shadow so `release_stage(1)` fires at minimum latency, while `Window 2` (`kSplit = 96 = 16 × 6`) paces every `REDG.E.ADD.EF` with exactly `6` `MOV` instructions (zero tail loop, cutting peak `REDG` `di/dt` vs `split=80`'s `3` `MOV`s/REDG -> **`dPej = -0.14..-0.32 W`**). At `split=16`, `Window 1` under-fills RS-WGMMA and packs `7` `MOV`s/REDG into Window 2 (`+0.38 W Pss`, `-1.1 T`).
3. **Zero-Register Host-Passed `Sup` Tail Steal (`TPOW_PIPE_SUP_STEAL=1`)**:
   - Passing `steps + 1` directly from host (`launch_pipe_l12`/`launch_pipe_l34`) to `Main<4,4>` and `Mid<4,2>` avoids adding a live `my_steps` GPR (`l12<4,4>` `159->158`, `l12<1,2>` `160->159`, `l34<4,4>` stays `165`). On `iter + 1 == total_steps`, `Main+Mid+SideReg` absorb `rows 1052..1055` of grid `n_full - 1` (`+40 us`), allowing `Sup` to drop `32` steps (`-1.28 ms`) on BOTH passes — eliminating `+385 us` of `Sup` startup/drain tails and idling `4` SMs `1.1 ms` early per pass.
4. **Asymmetric vs Symmetric Spin-Wait Physics (`TPOW_PIPE_L3_SPIN_NS=512u`)**:
   - In asymmetric `L3@B || L4+head@A`, `L3` producers (`Main_uB`, `Mid_uB`, `SideReg_uB`) have `~2,500 cyc` (`~2,000 ns`) of permanent slack per step (`~726k` unthrottled `ld.acquire.gpu` loads/bundle); throttling their retry loop (plus `L1` `Sup_uA` `sup_cons_done`) via peeled `nanosleep.u32 512` eliminates global coherence noise with zero critical-path penalty.
   - In contrast, symmetric `L1@A || L2@B` (`L12_SPIN_NS={256,512}`: `-2.1..-2.6 T`) and consumer waits (`L4_SPIN_NS=256`: `-2.3 T`, `L2/L4 Sup`: `+0.43 W Pss, +1.15 W Pej`) have zero permanent slack and strictly require zero-latency `do..while` spins (`SpinNs=0`).
5. **TDP-Capped VM vs EDP-Limited Live Yukon Translation**:
   - On `400 W`-pegged `h100-nvl-vm-1` (`67–70 C`), raising `eff` by **`+0.00573` (`+0.64%` MACs/cycle)** raises `C_dyn` by `+0.32%` -> the `394 W` TDP cap pulls SM clock `-4.2 MHz (-0.32%)`, still netting **`+3.25..+4.09 TOPS` (`+0.32%` `TOPS/W`, `dPss <= 0`, `dPej <= 0`)**. On cooler `54 C` NVL silicon (`Job 8011` `bwrap` check, closer to live Yukon's `<= 55 C` gate and `354 W` EDP regime), SM clock held `+0.98 MHz` at `-0.28 W Pss`, turning `+0.00623 dEff` into **`+9.99 TOPS`**.
6. **Falsified Ring/Cache Experiments on `400 W` NVL**:
   - `ring_main` `R=4` (`12 MiB`, `0` spills): **`-15.162 TOPS (0/2, -15.02 MHz)`** — doubling overwrite period from `80 us` to `160 us` lets dirty L2 lines spill to HBM3.
   - `ring_main` `STG.NA.EN` (`-1.355 T 0/2`) & `STG.NA.EL` (`-2.307 T 0/2`): `STG.NA.EF` is strictly optimal.
   - `TPOW_PIPE_T_WAIT=14`: **BIT-EXACT MISMATCH** (`issue_step(iter, 15)` runs before `t==14` wait -> `ring_main` WAR hazard); `t==13` is the exact tightest safe producer wait.

## 16. Stage-0 Silicon Closure of Fused `L0 (embed) -> L1@uGPU_A || L2@uGPU_B` (`neon-l0l1l2-fusion`, 2026-12-20, atop `1efa237` / `836a546`)

### 16.1 Hypothesis & Test Matrix (9 Bit-Exact Zero-Spill Stage-0 Architectures)
- **Hypothesis**: Inside `836a546`'s `66:66` Split-`uGPU` pipeline (`L1@uGPU_A || L2@uGPU_B`), fusing `L0` (`embed`, `K=64`, `1/64`th of `L1` MACs) into `hidden_pipe_l12` via a `3.0–6.0 MiB` L2 `X1_ring` could eliminate standalone `embed_panel_v4` (`2.206 ms/bundle` on NVL) and `100%` of `X1` HBM3 reads + writes (`-524 GiB/trial`, `75%` of total activation HBM3 traffic).
- **Exact Packing & Verification**: All 9 variants packed `X0` (`12 KiB` SW64) + `W0` (`16 KiB` SW64 pre-swizzled) into the two dead `24 KiB` Stage-1 `X` holes (`kSmem = 231,488 B`, zero `W1` `KREUSE=1` collision), stored `b0_swap[fc]` in unused bias bank 1 (`cached[256..511]`), used unused `kHeadBarOffset` for `l0_ready`, and passed **`100%` bit-exact verification (`diff_vec16 = 0` over `103,809,024 uint4s` = `1,584 MiB` `K=2` full grids with `first_unit = 2^36 + 12345`)** with `0` `C751x` warnings and `STACK:0 LOCAL:0` on `Main<4,4>` (`161–166` regs) & `Mid<4,2>` (`161–163` regs).
- **Hardware / Toolchain**: `NVIDIA H100 NVL 94GB` (`60.0 MiB` L2 = `30 MiB/uGPU`, `400.0 W` cap, `h100-nvl-vm-1`) and `NVIDIA H100 80GB HBM3` (`50.0 MiB` L2 = `25 MiB/uGPU`, `700.0 W` cap, `h100-sxm-1`), `CUDA 13.4.92`, `-arch=sm_90a`, soaked `2`-pair ABBA over `K=8` grids (`6.64 GB` `X1`, `2,048` steps/SM) directly vs exact `836a546` `B0_BASE` (`embed_panel_v4` + `hidden_pipe_l12`).

### 16.2 Measured `400 W` `h100-nvl-vm-1` & `700 W` `h100-sxm-1` Shootout Table (`100%` Bit-Exact, `0/2` Across All 9 Variants -> **HARD NO-GO**)
Reference `B0_BASE_836a546` on `400 W` NVL (`66–68 C`): **`1,251.94 TOPS`** | **`87.62 ms/b`** (`embed_panel_v4` = **`2.206 ms/b` = `1,330 cyc/stp`** + `hidden_pipe_l12` = **`85.41 ms/b` = `49,992 cyc/stp`**; total **`51,322 cyc/stp`**) | **`315.92 mJ/TOP`**.

| Variant | Architecture | Regs (`4x4`/`4x2`/`1x2`) | NVL `dcyc/stp` | NVL `dfeff` (MHz) | NVL `dms/b` | NVL `dTOPS` | NVL `dmJ/T` | SXM `dcyc/stp` / `dTOPS` |
|---|---|---|---:|---:|---:|---:|---:|---:|
| `F3_R1_S16_EF` | 66-SM `uGPU_A` `L0`, 1-slot `3.0 MiB` `X1_ring`, `S=16` `X0_buf` | `168(S128)/163/168(S112)` | `+12,464.8` | `+103.22` | `+12.66` | **`-157.16`** | `+47.71` | `+16,026 / -272.85` |
| `F4_R2_SH4_EF` | 66-SM `uGPU_A` `L0`, 2-slot `6.0 MiB` `X1_ring`, `4×` DSMEM `X0` (`0 B` buf) | `166(S0)/163(S0)/168(S112)` | `+7,864.7` | `+69.61` | `+7.89` | **`-102.76`** | `+29.56` | `+7,783 / -148.90` |
| `F2_R2_S16_EN` | 66-SM `uGPU_A` `L0`, 2-slot `6.0 MiB` `X1_ring` (`STG.NA.EN`), `S=16` | `166(S0)/163(S0)/168(S112)` | `+5,005.6` | `+39.45` | `+5.48` | **`-73.50`** | `+19.64` | `+5,312 / -117.33` |
| `F1_R2_S16_EF` | 66-SM `uGPU_A` `L0`, 2-slot `6.0 MiB` `X1_ring` (`STG.NA.EF`), `S=16` | `166(S0)/163(S0)/168(S112)` | `+4,969.4` | `+44.34` | `+5.06` | **`-68.32`** | `+16.85` | `+5,125 / -107.40` |
| `F7_OPT_A_EF` | 66-SM `uGPU_A` `L0` + `X0BatchReady` (1/16) + `X0_EN` + hidden `X1Cons` | `168(S0)/163(S0)/168(S72)` | `+4,817.8` | `+44.59` | `+4.78` | **`-65.95`** | `+13.43` | — |
| `F6_COOP_AB_EN` | **132-SM Coop `uGPU_A`(even)+`uGPU_B`(odd) `L0`**, `X1_ring` (`STG.NA.EN`) | `162(S0)/162(S0)/168(S72)` | `+2,360.5` | `+14.69` | `+2.89` | **`-41.27`** | `+10.52` | — |
| `F5_COOP_AB_EF` | **132-SM Coop `uGPU_A`(even)+`uGPU_B`(odd) `L0`**, `X1_ring` (`STG.NA.EF`) | `162(S0)/162(S0)/168(S72)` | `+2,183..+2,370` | `+24.55..+24.82` | `+1.87..+2.18` | **`-26.24..-31.69`** | `+0.64..+6.93` | — |
| `F9_COOP_OPT_EF` | 132-SM Coop + hidden `Main_B` `stage-0` TMA in `L0_mma/epi` + `X0_EF` | `161(S0)/161(S0)/168(S72)` | `+1,848.6` | `+16.10` | `+1.95` | **`-27.30`** | `+6.36` | — |
| **`F8_COOP_OPT_EN`** | **132-SM Coop + hidden `Main_B` `stage-0` TMA in `L0_mma/epi` + `X0_EN` (Best)** | **`161(S0)/161(S0)/168(S72)`** | **`+1,893.6`** | **`+19.77`** | **`+1.76`** | **`-24.62`** | **`+3.54`** | — |

### 16.3 Zero-Spill Per-Role & Per-Phase `h100-nvl-vm-1` Cycle Breakdown (`K=8`, `cyc/step`)
- **`B0_BASE` `L1||L2`**: `Main_A = 50,187.0` (`L1_loop = 47,956.9` [`t13_cons = 493.8` slack], `L1_epi = 1,750.0`), `Main_B = 50,272.7`, `Mid_B = 50,306.9`, `SideReg_B = 50,305.6`, `Sup_uA = 49,825.6`, `Sup_uB = 50,082.9` (+ standalone `embed_panel_v4` = `1,330` -> `51,322` total).
- **`F1_R2_S16_EF` (`66`-SM `uGPU_A`-only)**: `Main_A = 56,758.5` (`L1_loop = 49,300.9` [`t13_cons = 495.4`, `t13_x1p = 762.6`], `L1_epi = 961.9`; `L0_tot = 5,769.0` = `L0_sha 654.2 + w_x1c 648.1 + w_x0r 708.7 + w_e1 355.1 + L0_tma 681.5 + L0_mma 1,117.7 + L0_epi 1,603.7`), `Main_B = 57,315.7`, `Sup_uA = 54,646.4`. Notice `L1` core (`48,043`) + `L1_epi` (`962`) = `49,005` (no `W1` L2 collapse on `30 MiB/uGPU`), proving `F1`'s penalty was `L0` serialization (`5,769 cyc/stp`) + `uGPU_B` lockstep idle stalls, NOT `W1` thrash.
- **`F5_COOP_AB_EF` (`132`-SM Cooperative `uGPU_A` even + `uGPU_B` odd)**:
  - `Main_A = 53,423.6` (`L1_loop = 49,274.3`, `L1_epi = 1,307.0`, `L0_sum = 2,238.5` = `L0_sha 361.6 + L0_e1 107.4 + L0_tma 352.8 + L0_mma 685.1 + L0_epi 731.6`).
  - `Main_B = 53,678.5` (`L2_loop = 49,291.1`, `L2_epi = 977.4`, `L0_sum = 2,589.3` = `L0_sha 381.6 + L0_e1 106.9 + L0_tma 353.8 + L0_mma 672.8 + L0_epi 719.5 + post_w 354.8`).
  - Hiding `Main_B`'s `post_w` + `stage-0` TMA behind `L0_mma/L0_epi` (`F8_COOP_OPT_EN`) cut `dcyc` to `+1,893.6` (`-24.62 TOPS`), hitting the physical floor.

### 16.4 Three Fundamental Physical Laws Closing `L0 -> L1 || L2` Fusion on `60 MiB` Hopper (Do NOT Re-Test)
1. **Standalone `embed_panel_v4` (`1,330 cyc/stp`) Is Structurally `1.7×` Faster Than Fused `L0` (`2,239 cyc/stp`) on `132` SMs**: Standalone `embed_panel_v4` keeps `W0` (`128 KiB`) `100%` stationary in SMEM (`0` `W0` TMA cycles) and hides `100%` of `X0` SHA-256 on warp-specialized `WG2` behind `WG0/WG1` WGMMA+epilogue (`0` serial SHA-256 cycles). Inside `hidden_pipe_l12`, `W1`/`W2` already occupy `229 / 232 KiB` SMEM and all 3 WGs hold `c[128]` (`159–161` regs), forcing every fused `L0` step to pay serial `L0_sha` (`362`), cold `L0_tma` (`353`), `L0_e1` (`107`), `L0_mma` (`685`), and `L0_epi` (`732` cyc/stp at `0.5×` cooperative rate = `2,239 cyc/stp` floor vs `1,330 cyc/stp` standalone -> `>= +1,850 cyc/stp` net cycle inflation). Running `L0` on `uGPU_A` alone (`66` SMs, `F1/F7`) doubles this penalty (`+4,818..+4,969 cyc/stp`) because `uGPU_A` only has `494 cyc/stp` slack and stalls `uGPU_B` (`66` SMs) in lockstep.
2. **`60 MiB` L2 Dirty-Eviction Cliff (`39.5 -> 48.75 MiB`) Destroys Most of the `-524 GiB/trial` HBM3 Energy Win**: `836a546` already holds `39.5 MiB` in L2 (`W1 16 + W2 16 + Y1_ring 6.0 + Y1_sup 1.5`). Adding `X1_ring (6.0) + X1_sup (1.5) + X0_buf_A+B (1.5) + W0 (0.25) = +9.25 MiB` pushes L2 to `48.75 MiB / 60 MiB`, crossing the same `~42–45 MiB` dirty-eviction cliff seen at `R=4` `ring_main` (`45.5 MiB`, `-15.16 TOPS`). Switching `X1_ring` `STG` from `EF` (`F5`) to `EN` (`F6`) at identical cycles (`53,682` vs `53,661`) immediately dropped clock `-10.1 MHz` (`+3.59 mJ/TOP`) by evicting `Y1_ring`/`W1`/`W2`, while `EF` partially flushes `40 us`-lived `X1_ring` dirty lines to HBM3. Across the collinear `F7 -> F5 -> F8` regression (`+14.0 TOPS` / `-2.66 mJ/TOP` per `1,000` cyc saved), even the unreachable `dcyc = 0` intercept lands at `dmJ/TOP ≈ +0.6..+1.0 mJ/TOP` (`~0 TOPS`).
3. **In-Register / Cluster-SMEM Direct `L0 -> L1` (`0` `X1_ring`) Is Also Closed**: Computing `X1` inline per `K`-step `t = 0..15` across `4` `uGPU_A` `Main<4,4>` clusters still requires `4×` `L0` recomputation (`4` `L0` tiles/SM/strip = `3,072` Tensor Core cycles + `1,500` epilogue cycles = `+4,572 cyc/stp`) plus `512 B × 4 = 2 KiB` local spilling of `L1`'s live `c[128]`. **Verdict: DEAD-END / NO-GO — `tpow_solver.cu` untouched.**

## 17. Per-Cluster `%globaltimer` / `nsys` Anatomy, Inter-Kernel Occupancy-Notch EDP Law, `4 × 1.5 MiB` Half-Channel Split-Phase Ring (`SPLIT_K16`), & Cool-`UBLKRED` (`UBLK_DEFER=0`) Closure (`carbon-pipe-turbo`, 2026-12-20, atop `836a546` & `da07031` / `4e7323d`)

### 17.1 Exact Per-Cluster `400 W` NVL Silicon Anatomy (`angle1_nvl.log`, Job `7929`; `NVIDIA H100 NVL 94GB`, driver `595.91.07`, `CUDA 13.4.92`, `2,048` steps/bundle)
- **Hardware Tensor Core Cycle Roof**: Exact Hopper `sm_90a` Tensor Core floor is **`49,152.0` cyc/tile** on `L1..L3` (`192 × 256 × 4096 / 4096`) and **`49,536.0` cyc/tile** on `L4+head` (`+384` cyc for `192 × 32 × 256` `W5`).
- **`PIPE_L1@uGPU_A || L2@uGPU_B` (`wall = 85.117 ms` pre-`SUP_STEAL`)**:
  - `uA_Main_c0..c3` (`L1`, `64` CTAs): `f_eff = 1,211.5..1,218.1 MHz` (`-6.6 MHz` NAFLL droop on `18`-SM `GPC0` shared with `uA_Sup`), **`act/til = 49,148.1..49,438.0` (`99.4–100.0%` TC roof)**, `t13_spn = 857.8..1,130.4` cyc (`1,983..2,005` steps), `t15_cyc = 417..467`, `epi_cyc = 1,416..1,423`.
  - `uB_Main_c4..c6` (`L2`, `48` CTAs) & `uB_Mid` (`8` CTAs): `f_eff = 1,214.7..1,218.7 MHz`, **`act/til = 48,728.9..49,198.1` (`~99.9%` TC roof)**, `start_cyc = 87,636..90,209`, `t13_spn = 1,237.1..1,575.5` cyc.
  - **`uB_SideReg<1,2>` (`L2`, `8` CTAs — SOLE STEADY-STATE PACEMAKER)**: `start_cyc = 84,392`, **`t13_spn = 0.0` (`0.0` spin!)**, **`act/til = 50,319.1` cyc/tile** (`+1,120..+1,590` cyc slower than `Main`/`Mid` due to `M=1` unicast `2 × 32 KiB = 64 KiB/step` `W2` TMA load saturating TPC TMA bandwidth; `t15_cyc = 1,511.9`).
  - `uB_Sup<1,2>` (`2` CTAs): `start_cyc = 425,304`, `end = 85.117 ms` (`+264.8 us` 8-step drain tail after `uB_SideReg`, eliminated by `da07031`'s `TPOW_PIPE_SUP_STEAL=1`).
- **`PIPE_L3@uGPU_B || L4+head@uGPU_A` (`wall = 85.849 ms` pre-`SUP_STEAL`)**:
  - **`uA_Main_c0` (`L4+head`, `16` CTAs on `18`-SM `GPC0` shared with `uA_Sup` — SOLE STEADY-STATE PACEMAKER)**: `f_eff = 1,218.0 MHz` (`-6.5 MHz` NAFLL droop vs `c1` `1,224.5 MHz`), `start_cyc = 93,828`, **`t13_spn = 0.0` (`0.0` spin!)**, **`act/til = 50,996.2` cyc/tile** (`+1,045` cyc slower than `c1..c2` due to `18/18`-SM `GPC0` L2-port sharing with `uA_Sup`'s non-multicast `1.0 MiB/tile` `W4` TMA), `t15_cyc = 1,576.7`, `epi_cyc = 2,346.9`.
  - `uA_Main_c1..c3` (`L4+head`, `48` CTAs): `f_eff = 1,221.4..1,224.5 MHz`, **`act/til = 49,951.3..50,172.7` (`99.17%` of `49,536` TC roof)**, `t13_spn = 948.3..1,284.4` cyc (pure slack behind `c0`).
  - `uB_Main_c4..c6` / `Mid` / `SideReg` (`L3`, `64` CTAs): `act/til = 49,199.7..49,614.0`, `t13_spn = 1,474.8..1,963.7` cyc (`2,029..2,041` steps waiting on `L4+head`).
- **Fundamental Ring Theorem**: Because **both** steady-state pacemakers (`uB_SideReg` in `L12` and `uA_Main_c0` in `L34`) already measure **`t13_spn = 0.0`**, the `2`-slot `6.0 MiB` L2 ring (`R = 2`) introduces **zero steady-state ring-capacity stall**; finer-grained ring elasticity cannot reduce pacemaker active tile time.

### 17.2 Three Physical Laws & Falsified Hypotheses Across 12 Waves (`>30` `sm_90a` Zero-Spill Binaries, All `25/25` Bit-Exact + CPU `tpow-kat` PASS; `tpow_solver.cu` Untouched at `da07031` / `4e7323d`)
1. **Inter-Kernel Occupancy-Notch EDP Law (`w3_suptail16`, Jobs `7989` & `8012` `nsys`)**: Offloading `Sup_uB`'s final 8 rows (`64` steps) into a zero-spill 16-CTA 1-wave parallel `sup_tail_row_l2_k` (`45.7 us` at `16/132` SMs between `132`-SM `l12` and `132`-SM `l34`, `REG:159 STACK:0`) raised **`dEff = +0.00286` (`eff = 0.90092`)**, **but** created a `394 W -> 70 W -> 120 W -> 70 W -> 394 W` double `di/dt` current step every `173 ms` bundle that pulled median SM clock down **`-11.18 MHz`** (`-6.84 TOPS` net). Never insert low-occupancy (`< 132`-SM) inter-pass kernels between full-device GEMM passes.
2. **Cool-`UBLKRED` Immediate Stage-1 Release vs `REDG=1` (`w4e_ublk_nd_sp64`, Jobs `8035, 8044, 8046, 8058`)**: Setting `TPOW_HEAD_REDG=0 + TPOW_PIPE_W5_TMA=1 + TPOW_HEAD_UBLK_DEFER=0 + TPOW_HEAD_MOV_SPLIT=64` (`l34<4,4>: REG 166 -> 163, STACK:0`) eliminated `UBLK_DEFER=1`'s `~1,300`-cyc stage-1 hold and swept **`4 / 4` pairs (`+1.549 TOPS` mean / `+1.202` med, `+0.00218 dEff` up to `0.90228`)** over `R45b` (`84bc47b`, `REDG=0`). In direct head-to-head ABBA against `da07031` (`REDG=1`, Job `8058`), cool-`UBLKRED` held **`+1.93 MHz (2/2)`** higher SM clock (`+0.86 MHz` at `NS=0`), **but** lost **`-1.253 TOPS (0/2, dEff = -0.00220)`** (`-1.438 T` at `NS=0`) because `REDG=1` releases stage-1 *before* global reduction (`0` `STS.128 + UBLKRED + wait_group.read 0` delay on `release_stage(1)`).
3. **`4 × 1.5 MiB = 6.0 MiB` Half-Channel Split-Phase Ring (`TPOW_PIPE_SPLIT_K16=1`, Job `8078`) & `da07031` Local-Optimum Closure (Jobs `8053..8129`)**:
   - **`TPOW_PIPE_SPLIT_K16=1`** (`LO` panels `0..15` / `HI` panels `16..31` split `prod_done`/`cons_done` with `t==5` acquire & `t==7` early half-release, `0` extra L2 ring bytes, `l34<1,2/4,2/4,4> = REG:166/158/165`, `l12 = REG:161/158/158`, `STACK:0`): Raised **`dSMm = +1.46 MHz (2/2)`** via half-strip `di/dt` desynchronization, **but** lost **`-2.945 TOPS (0/2, dEff = -0.00309)`** (`2×` L2 sync atomics + `t==5,7` checks add `~160` cyc/tile against `0.0` pacemaker ring-stall cycles).
   - **`TPOW_PIPE_SIDEREG_PHASE=1`** (`SideReg<1,2>` `rq*8` `W` panel rotation, Job `8078`): **`dPej = -1.31 W (2/2), dEff = +0.00140`**, **but `-1.053 TOPS (dSMm = -3.11 MHz 0/2)`** because staggering `SideReg`'s `X` panels behind `Main`'s `L2::evict_first` reads forces duplicate `ring_main` DRAM re-reads (`TPOW_PIPE_B_PHASE=16`: `-0.54 T`; `TPOW_PIPE_CSTAGGER_L4=3000u`: `-2.031 T 0/2, +1.23 MHz, dEff = -0.00228`).
   - **`t==15` Pre-`wait_stage(1)` Stage-0 Issue Atop `SUP_STEAL=1` (`T15_BOTH`, Job `8071`; `T15_L12`, Job `8076`)**: `-0.697 T (0/2)` and `-1.912 T (0/2)` (`wait_empty(0)` before `wait_stage(1)` stalls `WG0` `t==15` WGMMA arrival on slowest cluster peer).
   - **Spin-Wait Pacing (`L1_SPIN_NS = {128u, 512u}` w/ `REG:158` pointer-hoist diet, Job `8082`; `L3_SPIN_NS = {0u, 64u, 256u}`, Jobs `8058, 8082, 8103`)**: `L1_SPIN_NS=512u` + diet `-0.050 T (1/2, dPej -1.06 W 2/2)` (`-0.980 T` without diet at `REG:160`), `L1_SPIN_NS=128u` `-1.207 T (0/2)`; `L3_SPIN_NS=0u` `-1.438 T (0/2)`, `64u` `-0.487 T (1/2, dSMm +1.66 MHz 2/2, dPej -0.48 W 2/2)`, `256u` `-0.447 T (0/2)` -> confirms `da07031`'s `L3_SPIN_NS=512u, L1_SPIN_NS=0u`.
   - **`L4+head` Epilogue & Overlap Micro-Tweaks Atop `da07031` (Jobs `8076, 8084, 8093, 8103, 8117, 8129`)**: `MOV_SPLIT=64` under `REDG=1` (`-1.985 T 0/2`), `GPR_KOFF_H1M4=1` (`REG:165`, `-1.110 T 0/2`, `+DIG_OPT+NOBAR` `-0.642 T 0/2`) — faster Window-2 refills bunch `16 × REDG.E.ADD` bursts into L2; `HEAD_WG_STAGGER_NS=48u` (`REG:165`, `-1.258 T 0/2`); `REDG_DUAL_PAIR + DIG_REDG_OPT` (`-2.179 T 0/2`); `W5_TMA_NOBAR=1` (`-0.003 T 1/2, dPss -0.11 W 2/2, dPej -0.56 W 2/2, dEff +0.00152` up to `0.90464`, clock-traded on `394 W` cap); `PARC4=3 + W0 R=10 Par32-D4` (`+0.005 T 1/2, dPss -0.11 W 2/2, dPej -0.30 W 2/2`), `PARC4=4 (K=16, R=16)` (`-0.515 T 0/2`); `PARC4_EMB_PAIRS={54,58} + W5_TMA_NOBAR` (`+0.154 T / +0.096 T 1/2, dPss +0.03..+0.08 W` — fails `#491` `dPss <= 0`); `HEAD_ASYM_WG0=1` (`spills=8`), `PIPE_SHFL_DESC=1` (`spills=6`), `HYBRID_WG2_UBLK` (`spills=2`), `L4_B8_NOT15` (`C751=2`), and Wave 1–2 `836a546` screens (`PIPE_Q4` `-77.7 T`, `LATE_ACQ` `-3.85 T`, `T15_SHADOW` `-3.92 T`, `L4_POST_CONS` `-2.64 T`, `REL_T0` `-0.64 T`, `SUP_XHINT` `-0.41 T`, `MASK_HOIST` `-0.33 T`, `NOMEMSET` `+0.05 T`) all falsified and reverted cleanly.

## 18. HBM3 DRAM / L2 Forensics, Hardware Persisting L2, Asymmetric Last-Reader Demotion, & Drift-Sync Closure (`neon-l2-dram-forensics`, 2026-12-20, atop `4e7323d` / `da07031`)

### 18.1 Hardware Probe & Exact Stage-0A HBM3 DRAM Leak Map of `da07031` (`400 W` `h100-nvl-vm-1`)
- **Hardware Capabilities (`hw_probe`, Job `8062`, `NVIDIA H100 NVL 94GB`, `CUDA 13.4.92`, `sm_90a`)**:
  - `ncu` returns `ERR_NVGPUCTRPERM` inside the NVL VM (no perf-counter permission).
  - Exact L2 geometry: **`60.00 MiB`** = **`16` ways × `3.75 MiB/way`** (`30.00 MiB` = `16 × 1.875 MiB/way` per `uGPU`), `persistingL2CacheMaxSize = 37.50 MiB` (`10` ways), `accessPolicyMaxWindowSize = 128.00 MiB`.
  - `cudaDeviceSetLimit(cudaLimitPersistingL2CacheSize, sz)` rounds strictly to `3.75 MiB` way multiples (`7.50 -> 7.50 MiB [2w]`, `8/10 -> 11.25 MiB [3w]`, `12 -> 15.00 MiB [4w]`, `16 -> 18.75 MiB [5w]`, `32 -> 33.75 MiB [9w]`).
  - Verified `cudaStreamSetAttribute(..., cudaStreamAttributeAccessPolicyWindow, ...)` IS preserved in CUDA Graph capture (`cudaGraphKernelNodeGetAttribute` returns exact `base_ptr`, `num_bytes`, `hitRatio=1.00`, `hitProp=2 [Persisting]`, `missProp=1 [Streaming]`).
- **Stage-0A Exact HBM3 DRAM-Leak Ablation (`stage0_{l12,l34}_nvl.log`, Job `8074`, soaked `67–71 C`, exact `da07031`, `K=8` grids = `6.336 GiB/pass`, `nrep=12` bracketed ABBA, `0` spills on all real modes, `diff_u4=0` on all legal modes)**:
  - **Method**: Bracket real `da07031` between exact `0%`-HBM3 (`*_TINY`, `384 KiB` hot-L2 stride) and `100%`-HBM3 (`192M` ring overflow / `4×` unshared `X` stride) counterfactuals to invert exact implied HBM3 traffic without `ncu`.

| Stage-0A Mode (`400 W` NVL, `K=8` = `6.336 GiB/pass`) | `TOPS` | `dTOPS` | `dSM` (MHz) | `dfeff` (MHz) | `dcyc/stp` | `dmJ/b` | Physical Interpretation |
|---|---:|---:|---:|---:|---:|---:|---|
| **`L12` (`M0_BASE = 1,277.47 T`, `33,649.9 mJ/b`)** | | | | | | | |
| `M1_RING_TINY` (`0%` `ring` HBM3, `384 KiB`) | `1,283.83` | **`+6.36`** | `+4.3` | **`+6.0`** | `-0.1` | **`-348.5`** | **`L12 ring_main` leak ceiling: `~36–48%` of `6.336 GiB` dirty writes (`~2.3–3.1 GiB/pass`)** |
| `M2_RING_192M_W` (`100%` `ring` dirty WB) | `1,264.77` | `-11.34` | `-13.9` | `-9.0` | `+67.9` | `+368.2` | Full dirty writeback floor |
| `M3_RING_192M_RW` (`100%` W + `100%` R miss) | `1,254.55` | `-20.53` | `-18.2` | `-16.9` | `+100.7` | `+399.5` | Full ring DRAM round-trip floor |
| `M4_X1_TINY` (`0.0×` `X1` HBM3 read) | `1,293.35` | **`+19.11`** | `+7.5` | **`+18.9`** | `+39.2` | **`-518.8`** | **Implied `L12 X1` read amplification: `α = 1.41× (TOPS) / 1.54× (mJ) / 1.70× (feff)`** |
| `M5_X1_4X_HBM` (`4.0×` `X1` HBM3 read) | `1,238.99` | `-35.26` | `-40.7` | `-25.6` | `+320.1` | `+825.8` | **`+2.6..+4.4 GiB/pass` excess `X1` HBM3 reads (`+5.5..+7.8 TOPS` ceiling)** |
| `M6_Y2_TINY` (`0×` `Y2` write) | `1,286.03` | `+13.14` | `+9.6` | `+13.9` | `+63.3` | `-773.8` | Irreducible `6.336 GiB` `Y2` write cost |
| **`L34` (`N0_BASE = 1,275.31 T`, `34,248.2 mJ/b`)** | | | | | | | |
| `N1_RING_TINY` (`0%` `ring` HBM3) | `1,277.94` | **`+2.63`** | `+2.1` | **`+3.7`** | `+50.1` | **`-402.7`** | **`L34 ring_main` leak (`~18%`, `2.4×` smaller than `L12` — no `6.336 GiB` `Y2`!)** |
| `N2_RING_192M_W` / `N3_RING_192M_RW` | `1,264.8 / 1,254.0` | `-12.17 / -23.87` | `-6.4 / -12.9` | `-6.6 / -19.8` | `+212 / +124` | `+244 / +842` | `L34` ring WB / RW floors |
| `N4_X3_TINY` / `N5_X3_4X_HBM` | `1,289.6 / 1,241.6` | `+14.33 / -34.64` | `+23.6 / -22.5` | `+13.2 / -32.4` | `-19 / +25` | `-384 / +1256` | **Implied `L34 X3` `α = 1.16–1.17×` (`0.94×` mJ)** — near-ideal `1.0×`! |
| **`N6_W_TINY`** (`0` spills) | **`1,277.33`** | **`+0.03`** | `-2.1` | `+0.7` | `+28.8` | `+424.6` | **Suspect #3 CLOSED: `W1..W4` are ALREADY `~100%` L2-resident (`0` leak)** |

- **Root Cause of Both `L12` Leaks (Stage-0B `%globaltimer` Trace)**:
  - In `da07031` `L12`, `uA_Main_c1..c3` stay within `0.1 us`, while slow NAFLL `GPC0` `uA_Main_c0` drifts **`+17.5 us` (`0.42` strips)** behind `c1..c3`, and `L2` (`uGPU_B`) lags **`+70.7 us` (`1.70` strips)** pegged against `cons_done[iter - 2]`.
  - Because `X1` (`3 MiB/strip`), `ring_main` (`3 MiB/strip`), and `Y2` (`3 MiB/strip`) all share Hopper's single **`3.75 MiB` `evict_first` way** (`1.875 MiB/uGPU`), `5.25 MiB` of `EF 1.0` churn in `17.5 us` evicts `X1[iter, t]` before `c0` arrives (`α ≈ 1.50×`), and `10+ MiB` of churn in `70.7 us` flushes `~36%` of dirty `ring_main` lines before `L2` reads them.

### 18.2 Six Hopper `sm_90a` L2 / SASS / PTX Hardware Laws Uncovered
1. **Unhinted `UBLKCP` Ignores `accessPolicyWindow`; Unhinted `STG.E.NA.128` Obeys It**: SASS inspection proved plain `st.global.L1::no_allocate.v4.u32` emits `STG.E.NA.128 desc[UR]` bound to `c[0x0][0x208]` (the stream's `accessPolicyWindow`), whereas unhinted `cp.async.bulk` (`UBLKCP`) omits `desc[UR]` and defaults to `evict_normal`, evicting `W1/W2` (`-15.2` to `-21.5 T`). `missProp=Streaming` on `Y2` also loses `-7.0 T` vs explicit `STG.NA.EF 1.0`.
2. **`createpolicy.range.global` Out-of-Range Default Is `evict_normal`**: Addresses outside `[a, a+total)` receive `evict_normal` (NOT `secondary_priority`), evicting `W1/W2` (`-27` to `-33 T`).
3. **`nvcc 13.4` / `ptxas` `createpolicy` Aliasing & Scheduling Traps**:
   - `if (c) asm("createpolicy..."); else asm("createpolicy...");` without `volatile` aliases `c[0x3][0x60]` into `desc[UR8]`, corrupting `84%` of outputs (`diff_u4 = 347M`).
   - `asm volatile("createpolicy...")` inside `L4`'s hot `issue_l4` loop (or merging `L4` `EL 1.0` with `W4` `EL 1.0`) drops `l34<4,4>` `REG: 165 -> 163` and adds `+210..+290 cyc/stp` (`-0.0025 dEff`).
   - `if (is_ring)` inside `epilogue()` pushes `l12<1,2>` to spill `STACK:8..24` and mis-compiles `STG desc[UR24]`; using `USEL` on `epi_pol` keeps `l12<4,4>=158, l12<1,2>=159, 0 spills`, but hoisting `epi_pol` across the 8 epilogue stores (`w7_l1_ctrl_hoist`, identical to `TPOW_POL_HOIST=1`) independently loses **`-1.316 TOPS (0/2, Pair 1 -2.525 T, dEff -0.00129)`**!
4. **Hardware `L2` Persisting Set-Aside (`7.5 / 11.25 MiB`) & `L12` `ring_main` Promotion Hit Hopper's `W1+W2` Conflict Cliff**: With `32 MiB` `W1+W2` (`53%` of `60 MiB` L2) + `12.7 GiB/pass` `X1+Y2` streaming, carving `2–3` Persisting ways (`7.5 / 11.25 MiB`) or promoting `6 MiB` `L1 ring_main` to `EL/EN` (even with cool per-store `createpolicy` at `l12<4,4>=158`, `Y2` strictly `EF 1.0`) shrinks `W1+W2`'s set headroom and drops SM clocks `-1.8..-3.1 MHz` (`-1.79..-2.11 TOPS 0/2`). Inverse Persisting (`33.75 MiB` `9` ways for `W1+W2` / `W3+W4`) lost `-29.47 T` (`L12`) and `-10.57 T` (`L34`).
5. **Asymmetric Last-Reader Demotion Proves `c0` Order Yet Still Collides with `W`**: Reversing `X1` `EN` from wrong-direction (`c0..c2 EN, c3 EF`: `-10.74..-19.53 T`) to true last-reader demotion (`c1..c3 EN, c0 EF 1.0`: `-2.802 T 0/2`) recovered `+7.9 T` (confirming `c0` is last and Hopper `EF 1.0` demotes on hit!), yet even `1.26 MiB` of live `X1` `EN`/`EF 0.5` collides with `W1/W2`. `st.global.wt` lowers to `STG.E.128.STRONG.SYS` (system fence, unusable for `Y2`).
6. **Universal Sync Law (Slack Producer vs Consumer)**: Adding `prod_done`/`cons_done` inter-cluster drift caps on consumers (`L2_CSYNC`, `L4_CSYNC`) or homogeneous `L1` (`L1_PSYNC`) raises clocks (`+1.8..+3.8 MHz`) but cuts `dEff` by `-0.0017..-0.0020` (`-0.67..-0.95 T`, confirming live Yukon `26dce282` EDP Law). ONLY gating slack producer **`L3 Main<4,4>`** (`L3_PSYNC`) avoids critical-path stall (`+0.0006..+0.0011 dEff`).

### 18.3 Complete Full-Solver `2^22` Soaked `400 W` `h100-nvl-vm-1` Screen & Confirmatory Table (Waves 1–7, `>85` Zero-Spill `sm_90a` Binaries, `100%` Bit-Exact + CPU `tpow-kat`, Directly vs `da07031`)

| Candidate (`l12_44 / l34_44`, `0` spills, `0` C751) | Mode (Pairs, Temp) | `med / mean dTOPS` (Wins) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | Verdict (`#491` Gate) |
|---|---|---:|---:|---:|---:|---:|---|
| **Closed Hardware Persisting L2 & `L12` Ring Hints** | | | | | | | |
| `w2_l12d_pers7m5_cef` (`SetLimit 7.5M`, `L12+L34` Persisting STG, TMA EF) (`166/165`) | Pure (`2p, 69–70 C`) | **`-1.968`** (`0/2`) | `-2.35` (`0/2`) | `-0.01` | `+1.10` | `+0.00024` | dead-end (`W` ways cliff) |
| `w2_l12d_pers11_cef` (`SetLimit 11.25M`, `L12+L34` Persisting STG, TMA EF) (`166/165`) | Pure (`2p, 70 C`) | **`-2.106`** (`0/2`) | `-1.82` (`0/2`) | `-0.09` | `+0.30` | `-0.00024` | dead-end (`W` ways cliff) |
| `w1_l34_pers11_cen` (`SetLimit 11.25M`, `L34`-only Persisting STG, TMA EN) (`158/165`) | Pure (`2p, 70 C`) | `+0.210` (`1/2`) | `-0.26` | `+0.02` | `+0.94` | `+0.00033` | flat / worse `Pej` |
| `w7_l1_ctrl_hoist` (hoist-only `L12` `EF 1.0` control) (`158/165`) | Pure (`2p, 68–69 C`) | **`-1.316`** (`0/2`) | `+0.51` | `-0.13` | `-0.59` | `-0.00129` | confirms `POL_HOIST=0` |
| `w7_l1_cool_el10` (cool per-store `L1 ring EL 1.0, L2 Y2 EF 1.0`) (`158/165`) | Pure (`2p, 69 C`) | **`-1.974`** (`0/2`) | **`-3.08`** (`0/2`) | `+0.25` | `-0.01` | `+0.00074` | dead-end (`L12` `W` cliff) |
| `w7_l1_cool_en10` (cool per-store `L1 ring EN 1.0, L2 Y2 EF 1.0`) (`158/165`) | Pure (`2p, 69–70 C`) | **`-1.791`** (`0/2`) | **`-2.75`** (`0/2`) | `-0.04` | `-0.45` | `+0.00064` | dead-end (`L12` `W` cliff) |
| **Closed Asymmetric Last-Reader Demotion & Consumer Sync** | | | | | | | |
| `w4_x1_c0ef_en` / `f05` (`L1 X1` `c1..c3 EN/EF0.5, c0 EF 1.0`) (`159/165`) | Pure (`2p, 66–69 C`) | **`-2.802 / -2.875`** (`0/2`) | `-1.18 / -0.82` | `+0.09 / -0.02` | `-0.12 / -0.63` | `-0.0012 / -0.0015` | dead-end |
| `w5_l2r_sref_en_nv` (`L2 ring` `Main+Mid EN, SideReg EF`, no vol) (`159/165`) | Pure (`2p, 65–68 C`) | **`-0.948`** (`0/2`) | `+0.16` | `+0.07` | `+0.89` | `-0.00078` | dead-end |
| `w4_l4r_c0ef_en` (`L4 ring` `c1..c3 EN, c0 EF`) (`158/165`) | Pure (`2p, 69–70 C`) | **`-2.205`** (`0/2`) | `+1.27` (`2/2`) | `+0.04` | `+0.54` | `-0.00245` | dead-end (`asm volatile`) |
| `w4_x3_sref_en` (`L3 X3` `Main+Mid EN, SideReg EF`) (`158/165`) | Pure (`2p, 70 C`) | `+0.226` (`2/2`) | `+0.10` (`2/2`) | `+0.19` (`0/2`) | `+0.19` | `+0.00009` | fails `dPss <= 0` |
| `w1_l1_ps13_ns128` (`L1_PSYNC t=13 NS=128`) (`160/165`) | Pure (`2p, 66–68 C`) | **`-0.895`** (`0/2`) | `+0.01` | `+0.13` | `+0.15` | `-0.00064` | dead-end (`L1` barrier) |
| `w2b_l2c_t5_ns512_m4` (`L2_CSYNC t=5 NS=512`) (`159/165`) | Pure (`2p, 63–67 C`) | `+0.137` (`1/2`, P2 `-1.38`) | `+3.10` (`2/2`) | `+0.06` | `-0.51` | `-0.00202` | dead-end (`L2` barrier) |
| `w3_l4c_t13_ns512` (`L4_CSYNC t=13 NS=512`) (`158/163`) | Pure (`2p, 66–68 C`) | **`-0.668`** (`0/2`) | `+1.83` | `-0.04` | `+1.03` | `-0.00173` | dead-end (`L4` barrier) |
| **Real `0`-Extra-Reg `L34` Leads (`158/165`, Sub-Threshold / Fail Strict `#491` Dual-Mode Gate)** | | | | | | | |
| `w2_l34_pel_cef` (`L3 STG.NA.EL 1.0`, screen `2p` + conf `3p`) | Pure (`5p pooled`) | `+0.356 / +1.166` (`4/5`) | **`+0.98` (`5/5`)** | **`+0.07` (`1/5`)** | `-0.17` | `+0.00016` | fails Pure `dPss <= 0` |
| `w6b_l3_{el075,el05,ef05}` & `w2_l34_pen_cef` (`L3 STG` frac sweep) | Pure (`2p, 68–70 C`) | `+0.39 / +0.61 / -0.13 / +0.51` | `+1.30/-0.18/+0.73/+0.27` | `-0.03/-0.15/-0.05/-0.11` | `+1.03/-0.21/-0.43/-0.43` | `-0.0006/+0.0006/-0.0006/+0.0002` | sub-noise (`<= +0.6 T`) |
| `cand_l3_ps13_128` (`L3_PSYNC t=13 NS=128 M==4`) | Pure (`5p pooled`) | **`+0.845 / +0.772` (`5/5`)** | `-0.38` | **`-0.08` (`4/5`)** | **`-0.24`** | **`+0.00082` (`5/5`)** | passes Pure |
| `cand_l3_ps13_128_vnni` (`L3_PSYNC t=13 NS=128 M==4`) | **VNNI (`3p, 66–68 C`)** | `+0.161 / +0.123` (`2/3`) | `-0.64` (`0/3`) | **`+0.15` (`0/3`)** | `-0.75` | `+0.00053` | **FAILS VNNI `dPss <= 0`** |
| `cand_l3_ps5_512` (`L3_PSYNC t=5 NS=512 M==4`) | Pure (`2p` + `4p` conf) | `+0.563 (2/2)` / `+0.296 (2/4)` | **`+1.83` (`4/4`)** | `+0.00` / **`+0.05`** | `-0.08` / `-0.54` | `+0.00114` / `-0.00045` | **FAILS soaked Pure `P3/P4`** |
| `cand_l3_ps5_512_vnni` (`L3_PSYNC t=5 NS=512 M==4`) | **VNNI (`3p, 69 C`)** | **`+0.158 / +0.334` (`3/3`)** | `+0.73` (`2/3`) | **`-0.11` (`2/3`)** | **`-0.17` (`2/3`)** | `-0.00027` | passes VNNI (`CPUmax 1.789`) |
| `cand_l3_pel_ps13_64` (`L3 EL 1.0 + L3_PSYNC t=13 NS=64`) | Pure (`2p`) / **VNNI (`3p`)** | `+0.508 (2/2)` / **`+0.376 (+0.589 mean, 3/3)`** | `-0.35 / -0.31` | `-0.01` / **`+0.04` (`1/3`)** | `-0.67` / `+0.56` | `+0.00060 / +0.00063` | **marginally fails VNNI `dPss <= 0`** |
| `cand_l3_pel_ps5_512` (`L3 EL 1.0 + L3_PSYNC t=5 NS=512`) | Pure (`2p`) / **VNNI (`3p`)** | `+0.343 (2/2)` / `-0.198 (1/3)` | `-0.95 / -0.33` | `-0.02 / -0.09` | `-0.63 / -0.66` | `+0.00091 / +0.00030` | **FAILS VNNI `dTOPS > 0`** |

- **Verdict (`da07031` Held as Local Optimum; `tpow_solver.cu` Untouched)**: Per `#491` strict dual-mode gate (`dPss <= 0 && dTOPS > 0` on Full-VNNI AND `dPss <= 0 && dPej <= 0 && dTOPS > 0` on GPU-Pure) and `AGENTS.md` Rule #6 (`+0.3%` noise discipline), no cache-hint, Persisting-L2, or drift-sync change cleared promotion on `da07031`. Both `L3_PSYNC` (`17/17` GPU-Pure screen wins) and `L3 STG.NA.EL 1.0` (`5/5` `+0.98 MHz` SM clock wins, viable only in `L34` because `L34` lacks `6.336 GiB` `Y2`) remain clean `0`-extra-register micro-tuning levers (`+0.3..+0.6 T`) worth re-checking atop future architectural wins that shift `L34` balance.

## 19. Pacemaker Strip Work-Stealing (`L2` `Mid<4,2> -> SideReg<1,2>` & `L4+head` `c1..c3 -> c0`), Exact 8-GPC `%smid` Topology, & Trailing-Reader Cold-`EF` Penalty Inversion Law (`carbon-pacemaker-steal`, 2026-12-20, atop `7a9d73b` / `da07031`, `0` solver edits)

### 19.1 Exact 8-GPC `132`-SM Physical `%smid` & NAFLL Topology on `h100-nvl-vm-1` (Correcting §17.1 `uA_Sup` Attribution; Jobs `8171`, `8263`)
- **`%smid` Stride Discontinuity + `f_eff` (`0.0 MHz` Intra-GPC Match) + 8-Round `(SupOn - SupOff)` 4-Deep TMA Differential Probe**:
  - Across `smid 0..63` (`4` TPCs × `8` GPCs = `64` SMs), `%smid` steps by **`16`**; across `smid 64..119` (`4` TPCs × `7` GPCs = `56` SMs), `%smid` steps by **`14`** (GPC 0's upper `4` TPCs are mapped at `smid 124..131`), with the two `9`-TPC (`18`-SM) GPCs placing their extra TPCs at `smid 120..123`:
    - **`uGPU_B` (`66` SMs)**: **GPC 0 (`16` SMs)** = `uB_Mid<4,2>` (`smid 0,1,16,17,32,33,48,49`) + `uB_SideReg<1,2>` (`smid 124..131`, identical `f_eff = 1,170.6 == 1,170.6 MHz`); **GPC 4 (`16` SMs)** = `Main_C3` (`uB_l4`); **GPC 5 (`16` SMs)** = `Main_C4` (`uB_l5`); **GPC 6 (`18` SMs)** = `Main_C5` (`uB_l6`, `16` SMs) + `uB_Sup<1,2>` (`smid 120,121`, `f_eff = 1,189.6 vs 1,189.3 MHz`).
    - **`uGPU_A` (`66` SMs)**: **GPC 1 (`16` SMs)** = **`Main_C0` (`uA_l0`, `smid 2,3,18,19,34,35,50,51,64,65,78,79,92,93,106,107` — lowest NAFLL clock bin on die, `-6.3..-10.2 MHz` below `GPC 2..3` across all GEMM passes)**; **GPC 2 (`16` SMs)** = `Main_C1` (`uA_l1`); **GPC 3 (`16` SMs)** = `Main_C2` (`uA_l2`); **GPC 7 (`18` SMs)** = **`Main_C6` (`uA_l3`, `16` SMs) + `uA_Sup<1,2>` (`smid 122,123`, `2` SMs)**.
  - **Differential Crossbar & `lcid`-Swap Proofs**: Toggling `uA_Sup` 4-deep `32 KiB` TMA traffic (`r3_dbg`, Job `8171`) shifted **only `Main_C6` (`+4,672 ns` NVL / `+3,296 ns` SXM)** while `Main_C0..C2` moved `-576..-96 ns` (`0` GPC sharing with `uA_Sup`). Swapping `lcid = 0 <-> 3` with zero stealing (`anat_c6_lcid0`, Job `8263`) kept `t13_spn = 0.0` and `act/til = 50,805.0` (`1,177.9 MHz`) `100%` pinned to physical **`Main_C0` (`GPC 1`)** (`Main_C6` at `lcid = 0` ran at `50,304.0` act/til with `661.6` cyc/tile slack), while a `< 0.25 ms` concurrent `132`-SM `%globaltimer` race (`ugpu_pm_race_main16_k`, `anat_race`) dynamically identified `Main_C0` (`266,784 ns` vs `265,568..265,824 ns`).

### 19.2 Zero-Spill Tile-Sequence Steal Architecture & Per-Cluster `%globaltimer` Inversion Table (`v4_anat_nvl.log`, Job `8263`, `12` Bundles = `1,216,512` Units, `SHA=5207e599689ec829` Exact)
- **Zero-Spill `sm_90a` Implementation (`38` Binaries, `C751 = 0`, `STACK:0 LOCAL:0` on Every Kernel)**: Kept single `issue_step` / `issue_l4` call sites with a zero-instruction PTX CSE barrier (`asm volatile("" : "+r"(v))`) blocking `ptxas` from hoisting quotient/remainder registers across `c[128]`, lowering `l12<4,2>` `REG:160 -> 159` (`l12<1,2>=161, l12<4,4>=158`) and `l34<4,4>` `REG:165 -> 163..164` (`l34<4,2>=158, l34<1,2>=168`). All `21` distinct `R = 2` work-stealing & fallback binaries passed **`43/43` cases (incl. `20`-bundle `2,027,520`-unit stress) + CPU `tpow-kat`** (`602/602` SXM + `387/387` NVL + `82/82` `2^22` NVL SHA checks, `0` mismatches).

| Pass & Variant (`400 W` `h100-nvl-vm-1`, Bundle #11) | Role (`Phys`) | `tiles` | `wall / end` (ms) | `f_eff` (MHz) | `tot_Mc` | `t13_spn` | `jmp_spn` | **`act/til`** | `t15_cyc` | `t0w_cyc` | `epi_cyc` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`L1||L2` `da07031` (`R=2`, no steal)** | `uB_Mid` (`GPC0`) | `2,049` | `88.244` (`-26.3 us`) | `1,170.6` | `103.299` | `1,594.8` | `0.0` | **`48,776.1`** | `1,546.5` | **`325.9`** | `1,375.8` |
| *(baseline: `SideReg` trails by `26.3 us`)* | **`uB_SideReg` (`GPC0`)** | `2,049` | **`88.270` (`+0.0 us`)** | `1,170.6` | **`103.329`** | **`0.0`** | `0.0` | **`50,385.8`** | `1,577.3` | **`432.2`** | `1,293.1` |
| **`L1||L2` `L2_STEAL P=64` (`R=2`)** | **`uB_Mid` (Thief)** | **`2,081`** | **`88.851` (`+0.0 us`)** | `1,180.6` | **`104.901`** | **`0.0`** | `0.0` | **`50,365.9`** | **`1,859.5`** | **`426.6`** | `1,421.2` |
| *(`+0.581 ms`, `+1.572M` cyc = `+1.52%`)* | `uB_SideReg` (Victim) | **`2,017`** | `88.774` (`-77.1 us`) | `1,180.6` | `104.809` | **`2,131.3`** | **`731.4`** | **`49,056.1`** | `1,426.8` | `458.4` | `1,345.4` |
| **`L1||L2` `L2_STEAL P=64` (`R=3`)** | **`uB_Mid` (Thief)** | **`2,081`** | **`89.158` (`+0.0 us`)** | `1,180.9` | **`105.284`** | **`0.0`** | `0.0` | **`50,549.8`** | **`1,896.8`** | **`480.5`** | `1,379.2` |
| *(`+0.888 ms`, `+1.955M` cyc = `+1.89%`)* | `uB_SideReg` (Victim) | **`2,017`** | `89.041` (`-116.6 us`) | `1,180.9` | `105.145` | **`3,036.7`** | `0.0` | **`49,048.6`** | `1,371.5` | `509.7` | `1,328.9` |
| **`L3||L4` `da07031` (`R=2`, no steal)** | **`uA_l0` (`C0`, `GPC1`)** | `2,049` | **`88.404` (`+0.0 us`)** | **`1,178.5`** | **`104.182`** | **`0.0`** | `0.0` | **`50,800.5`** | `1,429.0` | `426.8` | **`2,042.6`** |
| *(baseline: `C0` trails `C1..C6` by `25.0 us`)* | `uA_l1..l3` (`C1,C2,C6`) | `2,049` | `88.379` (`-25.0 us`) | `1,185.3..88.7` | `104.76..06` | `1,028..1,376` | `0.0` | **`49,851..50,054`** | `1,415` | `423..430` | **`2,010..24`** |
| **`L3||L4` `L4_STEAL P=64` (`R=2`, `C0` vic)** | `uA_l0` (`C0`, Victim) | **`2,017`** | `89.972` (`-53.1 us`) | `1,181.9` | `106.342` | **`1,670.4`** | **`801.3`** | **`50,205.0`** | — | — | `2,189.6` |
| *(`+1.621 ms`, `+2.365M` cyc = `+2.27%`)* | **`uA_l1..l3` (Thieves)** | **`2,059..60`** | **`90.025` (`+0.0 us`)** | `1,182.6..83.5` | **`106.547`** | `106..583` | `0.0` | **`51,094..51,531`** | — | — | **`2,887..903`** |
| **`L3||L4` `L4_STEAL P=64` (`R=3`, `C0` vic)** | `uA_l0` (`C0`, Victim) | **`2,017`** | `90.555` (`-76.5 us`) | `1,174.7` | `106.370` | **`2,325.8`** | `0.0` | **`50,364.6`** | — | — | `2,617.2` |
| *(`+2.227 ms`, `+2.684M` cyc = `+2.58%`)* | **`uA_l1..l3` (Thieves)** | **`2,059..60`** | **`90.631` (`+0.0 us`)** | `1,177.4..79.5` | **`106.866`** | `0..640` | `0.0` | **`51,191..51,781`** | — | — | **`2,913..924`** |

### 19.3 Complete Soaked `400 W` `h100-nvl-vm-1` `2^22` ABBA Table & Three Closing Physical Laws (Jobs `8155`, `8171`, `8239`, vs `da07031`)

| Candidate (`l12<1,2/4,2/4,4>` / `l34<1,2/4,2/4,4>`, `STACK:0`, `C751=0`) | Ring `R` | Pairs (`Temp`) | `med_dTOPS` (Wins) | `ddt` (ms) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | Verdict |
|---|---:|---|---:|---:|---:|---:|---:|---:|---|
| `l2_p48_pure` (`L2 Mid -> SideReg`, `P = 48`, `161/159/158`) | `R = 2` | `2p` (`69–70 C`) | **`-9.593`** (`0/2`) | `+54.74` | `+8.78` (`2/2`) | `-0.18` | `+0.28` | **`-0.01280`** | **FALSIFIED** |
| `l2_p64_pure` (`L2 Mid -> SideReg`, `P = 64`, `161/159/158`) | `R = 2` | `2p` (`70 C`) | **`-9.611`** (`0/2`) | `+54.74` | `+9.42` (`2/2`) | `-0.49` | `+0.44` | **`-0.01327`** | **FALSIFIED** |
| `l2_p80_pure` (`L2 Mid -> SideReg`, `P = 80`, `161/159/158`) | `R = 2` | `2p` (`70 C`) | **`-6.968`** (`0/2`) | `+39.57` | `+5.02` (`2/2`) | `-0.22` | `+0.06` | **`-0.00841`** | **FALSIFIED** |
| `l2_p96_pure` (`L2 Mid -> SideReg`, `P = 96`, `161/159/158`) | `R = 2` | `2p` (`70 C`) | **`-7.340`** (`0/2`) | `+41.72` | `+8.01` (`2/2`) | `-0.34` | `-0.17` | **`-0.01071`** | **FALSIFIED** |
| `l4_c0_p48_pure` (`L4 C1,C2,C6 -> C0`, `P = 48`, `168/158/164`) | `R = 2` | `2p` (`69–70 C`) | **`-9.501`** (`0/2`) | `+54.09` | `+8.22` (`2/2`) | `-0.34` | `-0.95` | **`-0.01242`** | **FALSIFIED** |
| `l4_c0_p64_pure` (`L4 C1,C2,C6 -> C0`, `P = 64`, `168/158/163`) | `R = 2` | `2p` (`70 C`) | **`-10.210`** (`0/2`) | `+58.16` | `+9.85` (`2/2`) | `-0.21` | `-1.13` | **`-0.01402`** | **FALSIFIED** |
| `l4_c0_p80_pure` (`L4 C1,C2,C6 -> C0`, `P = 80`, `168/158/164`) | `R = 2` | `2p` (`70 C`) | **`-8.646`** (`0/2`) | `+49.21` | `+6.34` (`2/2`) | `-0.26` | `+0.01` | **`-0.01053`** | **FALSIFIED** |
| `l4_c0_p96_pure` (`L4 C1,C2,C6 -> C0`, `P = 96`, `168/158/164`) | `R = 2` | `2p` (`70 C`) | **`-8.452`** (`0/2`) | `+48.13` | `+5.35` (`2/2`) | `+0.14` | `+0.05` | **`-0.00971`** | **FALSIFIED** |
| `l4_c0_p64_nb_pure` (`L4 C0 P = 64 + W5_TMA_NOBAR=1`, `168/158/163`) | `R = 2` | `2p` (`70 C`) | **`-9.261`** (`0/2`) | `+52.76` | `+7.57` (`2/2`) | `-0.24` | `-0.54` | **`-0.01181`** | **FALSIFIED** |
| `both_c0_64_64_pure` (`L2 P = 64 + L4 C0 P = 64`, `159/163`) | `R = 2` | `P1` (`70 C`) | **`-18.325`** | `+105.0` | `+13.94` | `-0.48` | `-1.36` | **`-0.02254`** | **FALSIFIED** |
| **`r3_ctrl_pure` (`9.0 MiB` `R = 3` solo control, ZERO steal)** | **`R = 3`** | `2p` (`68–70 C`) | **`-15.285`** (`0/2`) | `+87.11` | **`-9.90` (`0/2`)** | `+0.01` | `-0.52` | `-0.00404` | **FALSIFIED** (`120 us` dirty-L2 cliff) |
| `r3_l2_p64_pure` (`R = 3` + `L2 Mid -> SideReg P = 64`) | `R = 3` | `2p` (`70 C`) | **`-15.415`** (`0/2`) | `+88.10` | `+2.58` (`2/2`) | `-0.08` | `-0.16` | **`-0.01276`** | **FALSIFIED** (`-0.00872 dEff` vs `r3_ctrl`) |
| `r3_l4_p64_pure` (`R = 3` + `L4 -> C6 P = 64`) | `R = 3` | `2p` (`70 C`) | **`-24.946`** (`0/2`) | `+143.62` | `-2.16` (`0/2`) | `+0.09` | `+0.39` | **`-0.01768`** | **FALSIFIED** |
| `r3_both_64_64` / `80_80_pure` (`R = 3` + `L2 + L4`) | `R = 3` | `2p` (`70 C`) | **`-27.302 / -24.508`** | `+157.5 / +141.1` | `+6.96 / +4.55` | `-0.15 / +0.02` | `-0.61 / -0.58` | **`-0.0267 / -0.0217`** | **FALSIFIED** |

*(Confirmed pure-IPC negative `dEff` on `700 W` `h100-sxm-1` [`sxm_eff_diag.log`, Job `8159`]: `l2_p{48,64,80}_pure` `dEff = -0.01493 / -0.01401 / -0.01038`; `l4_p{48,64,80}_pure` `dEff = -0.01639 / -0.01891 / -0.01485`; `both_64_64_pure` `dEff = -0.02863`.)*

1. **Law 1 — Trailing-Reader Cold-`EF` Penalty Inversion (Why `SideReg` & `C0` Had Excess `act/til` — and Why Stealing Transfers It to the Thief)**:
   - Over **`80%`** of `uB_SideReg`'s `+1,610 cyc/tile` excess over `uB_Mid` (`50,385.8` vs `48,776.1`) and `uA_l0(C0)`'s `+950 cyc/tile` excess over `C1..C2` (`50,800.5` vs `49,850.8`) is **trailing-reader `L2::evict_first` DRAM re-read latency**, NOT intrinsic SM instruction work. When `Mid` steals `32` tiles (`2,081` tiles) from `SideReg` (`2,017` tiles), `SideReg` moves into the leading warm-L2 consumer pack and its `act/til` **drops `-1,337 cyc/tile` (`50,385.8 -> 49,048.6`)**, proving `M = 1` `W2` unicast adds only `+273 cyc/tile`. Simultaneously, `Mid` becomes the trailing last reader (`t13_spn = 0.0`), inheriting the cold-DRAM `X2` penalty (`act/til: 48,776.1 -> 50,365.9` [`R = 2`] / `50,549.8` [`R = 3`], `t0w_cyc: 325.9 -> 426.6 / 480.5`) **across `2,081` tiles instead of `2,049`** (`+1.57M..+1.96M` net cycles!). Identically in `L4+head`, `C0` drops `50,800.5 -> 50,205.0` while `C1, C2, C6` (`2,059..2,060` tiles) jump to `51,094..51,781` act/til (`epi_cyc: 2,020 -> 2,893..2,924` from trailing cold `ring_main` + `16 MiB W4` / `W5` conflict misses on stolen `cols 0..3`).
2. **Law 2 — `R = 2` `2.00`-Strip Phase-Swing Clamping**: Because `Thief` executes `2` tiles on strip `s*` (`Δ = +1`) while `Victim` executes `0` tiles (`Δ = -1`), a single stolen strip induces a **`(+1) - (-1) = 2.00`-strip relative phase jump**, exceeding `R = 2`'s peak-to-peak non-stalling consumer window `[-0.52, +0.52] = 1.04` strips (`Victim` spins `jmp_spn = 731..801` cyc/tile at `vic_jmp` + `t13_spn = 1,670..2,131` cyc/tile on `prod_done`, inflating idle SM clocks `+5.0..+9.9 MHz` while `dEff` drops `-0.0084..-0.0140`).
3. **Law 3 — `R = 3` (`9.0 MiB`, `120 us`) Dirty-L2 Writeback Cliff & Architectural Corollary**: Expanding `ring_main` from `R = 2` (`6.0 MiB`, `70.7 us`) to `R = 3` (`9.0 MiB`, `120 us`) pushes `ring_main` dirty writeback past Hopper's `3.75 MiB` `EF` horizon (**`-15.285 TOPS, -9.90 MHz`** on `r3_ctrl_pure` solo) and still suffers Law 1 (`-15.42..-27.30 TOPS`). **Never rebalance consumer tile counts (`2,049 != 2,049`) across `ring_main`**; keep all consumers at equal tile counts and shrink producer->consumer `ring_main` lag inside `< 3.75 MiB` instead. **Verdict: HARD NO-GO — `tpow_solver.cu` untouched at `da07031`.**

## 20. Just-In-Time Producer Pacing (`cons_done` Early Wait & `l2_prog`/`l4_prog`), `Y2`-vs-`Y1` `3.75 MiB` `EF`-Way Collision Law, & Tight-Lag Elastic-Coupling Closure (`neon-tight-lag`, 2026-12-20, atop `7a9d73b` / `da07031`)

### 20.1 Exact Stage-0 Live `%globaltimer` Residency & `RING_TINY` / `X1_TINY` Counterfactual Leak-Collapse Proofs (`400 W` `h100-nvl-vm-1`, `CUDA 13.4.92`, `sm_90a`, Job `8342`)
- **Two Exact Zero-Deadlock Producer Pacing Mechanisms Verified `100%` Bit-Exact (`diff_u4 = 0` over `6.336 GiB` `L12` & `201 MiB` `L34`, `0` spills, `0` C751)**:
  1. **Mechanism I — Early `cons_done[iter - 2]` Wait (`t = K_wait` in `2..9` vs `da07031`'s `t = 13`)**: `0` extra sync bytes, `0` extra stores/atomics on consumers, `0` extra registers (`l12_44 = R156..158/S0`, `l34_44 = R164..165/S0`), and automatically tracks the slowest consumer pacemaker (`SideReg` in `L2`, `Main_C0` in `L4`) on any harvested die.
  2. **Mechanism II — Mid-Strip `cons_prog` Progress Signal (`t = K_rel` in `6..10` -> Producer Waits at `t = 13`)**: `SideReg` leader (`cta_meta == 14<<4`, `PROG_SRC=0`) or `Mid` leader (`PROG_SRC=1`) writes `st.relaxed.gpu.global.u32 [c_pipe.cons_prog], iter+1` in `L12`; `4` `L4` cluster leaders (`(cta_meta & 0x3cu)==0`, die-independent `PROG_SRC=0`) or `c0` (`PROG_SRC=1`) signal in `L34`. Closed-form zero-bubble bound: $K_{\text{wait}} - K_{\text{rel}} \ge 15.7 - (T_{\text{cons\_wait}} - T_{\text{prod\_rel}})$ (`>= 5` at default `T_rel=2, T_cw=13`; `>= 2` at shifted `T_rel=0, T_cw=14`).
- **Live Hot Residency & Counterfactual Leak-Collapse Table (`s0_jit_l12.log`, `s0_jit_l34.log`, soaked `67–69 C`, `K = 8`, `nrep = 12` ABBA)**:

| Stage-0 Mode (`400 W` NVL, `K=8`) | Prod Spread (`us`) | Cons Lag / Spread (`us`) | `Y` Idle (`us`) | `dTOPS` vs Base | `dfeff` (MHz) | `dcyc/stp` | `dmJ/b` | Remaining `RTINY` / `X1TINY` Gap |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **`L12` (`6.336 GiB`, `J0_BASE = 1,280.5 T`)** | | | | | | | | |
| `J0_BASE` (`da07031`, `K_wait=13`) | `25.22` (`c0`) | `L2 +79.6 / SR +10.7` | `+13.1 / +38.0` | `0.00` | `0.0` | `0.0` | `0.0` | **`RTINY +7.15 T (+7.1 MHz)`**, `X1TINY +16.33 T` |
| `J2_CD5` (`cons_done @ t=5`) | **`0.45`** (`56×↓`) | `L2 +55.8 / SR +3.9` | `+13.4 / +14.0` | `+0.42` | `+1.7` | `+52.8` | `-119.1` | **`RTINY +4.68 T (+6.6 MHz)`**, `X1TINY +16.32 T` |
| `J4_CD3_R0W14` (`t=3, T_rel=0, T_cw=14`) | `0.16..5.79` | `L2 +48.3 / SR +5.8..0.1` | **`+5.8 / +6.5`** | `-2.93` | `-1.6` | `+49.2` | `+152.4` | **`RTINY +4.80 T (+3.1 MHz)`** (`56%` `feff` cut, `+4.8 T` floor!) |
| `J8_PROG8` (`SideReg @ t=8 -> L1 @ t=13`) | **`0.29`** (`87×↓`) | **`L2 +56.0 / SR +0.3`** | `+13.2 / +13.9` | **`+2.48`** | `+2.3` | **`-3.2`** | `-147.7` | `SR_lag` collapsed `36×` (`10.7 -> 0.3 us`) |
| `J9_PROG10_R0W14` (`SideReg @ t=10, R0W14`) | `0.26..3.55` | `L2 +48.1..51.0 / SR +0.2` | `+5.5 / +9.4` | `-0.18` | **`+3.4`** | `+147.6` | `-59.5` | `+148 cyc` tight-handshake stall cancels `+3.4 MHz` |
| **`L34` (`201 MiB S.part`, `K0_BASE = 1,278.6 T`)** | | | | | | | | |
| `K0_BASE` (`da07031`, `K_wait=13, NS=512`) | `0.22` | `L4_spr 25.54` (`c0`) | `+13.3 / +13.8` | `0.00` | `0.0` | `0.0` | `0.0` | **`RTINY +6.42 T (dcyc -112.9, dfeff +3.4 MHz)`** |
| `K2_CD5` (`L3 cons_done @ t=5, NS=512`) | `0.29` | **`L4_spr 4.45`** (`5.8×↓`) | `+13.2 / +13.8` | **`+1.12`** | `+0.2` | **`-35.1`** | `-227.1` | **`RTINY +2.35 T`** (**`-4.07 T` = `63%` leak+stall cut!**) |
| `K4_CD3_R0W14` (`t=3, R0W14, NS=256`) | `0.29` | `L4_spr 6.62` | **`+5.9 / +6.8`** | `-0.81` | `-1.6` | `-34.7` | `-543.1` | **`RTINY +1.63 T`** (**`-4.79 T` = `75%` cut!**) |
| `K6_PROG8` (`L4 4-ldr @ t=8 -> L3 @ t=13`) | `0.13` | **`L4_spr 0.51`** (`50×↓`) | `+13.2 / +13.5` | `-2.62` | `+1.1` | `+149.1` | `+608.4` | `dSM +5.4 MHz`, `+149 cyc` jitter stall |

### 20.2 Four Hardware Laws Governing Tight-Lag Producer Pacing on `60 MiB` Hopper (`400 W` NVL)
1. **The Irreducible `9.0 MiB > 3.75 MiB` `Y2`-vs-`Y1` `EF`-Way Collision Law (`L12`)**: Even when `Y1_idle` is crushed `6.3×` down to `+6.0 us` (`J4_CD3_R0W14`), `L2(iter)` still takes `40 us` to consume all 32 panels (`3.0 MiB`) of `Y1[iter]`. During that `40 us` read window, `Y2[iter - 1]` (`3.0 MiB` `STG.NA.EF`) + `X1[iter + 1]` (`3.0 MiB` `TMA EF`) + `Y1[iter]` (`3.0 MiB` `STG.NA.EF`) = **`9.0 MiB` (`2.4×` Hopper's single `3.75 MiB` `evict_first` way)** pours through the `EF` way, leaving an irreducible **`+4.7..+4.8 T`** `L12` ring leak (`CD5_RTINY=+4.68 T`, `CD3_RTINY=+4.80 T`). In contrast, `L34` lacks `3.0 MiB` `Y2` and genuinely collapsed `63–75%` of its ring leak (`+6.42 -> +2.35 / +1.63 T`).
2. **`X1` `EF` Re-Read Gap Is Insensitive to `c0` Cluster Spread (`L12`)**: Collapsing `L1 c0..c3` spread `56×` (`25.2 -> 0.45 us`) left `X1_TINY` completely unchanged (`BASE_X1TINY +16.33 T` vs `CD5_X1TINY +16.32 T`), whereas artificially staggering `c0..c3` across `15 us` (`w4_l12_kw_stg1`: `c0@13, c1@11, c2@9, c3@7`) lost **`-1.777 T (0/2, dSMm -1.73 MHz)`**.
3. **Tight-Lag Reduces `L1` `STG.NA.EL` Conflict by `+3.3 MHz`, Yet Still Hits the `W1+W2` Cliff**: Holding only `1` live strip (`3.0 MiB` vs `6.0 MiB`) of `Y1` under `srp7` / `cd6` improved `L1 STG.NA.EL 1.0` from Round-48's `-1.974 T / -3.08 MHz` to **`-0.674 T / +0.20 MHz`** (`USEL`) and **`-0.636 T / +0.81 MHz`** (zero-`USEL` CTA-uniform `if (is_L1_e) epilogue<...>` branch, `l12_44 = R159/S0`), **yet** `32 MiB W1+W2 + 3 MiB EL Y1` still fails vs `EF 1.0` (`-0.31..-2.67 T`).
4. **Tight-Lag Elastic-Coupling & `400 W` TDP-Rebound Cancellation Law**: Shrinking producer-consumer elasticity below `~12–15 us` (`t <= 5` or `K_rel >= 6..10`) exposes `uGPU_A <-> uGPU_B` to random `5–10 us` NAFLL droop / HBM3 refresh jitter, inducing `45–150 cyc/step` micro-stalls (`dEff = -0.0009..-0.0032`). Under the `394 W` TDP cap, idle stall cycles rebound SM clock `+1.0..+2.6 MHz (2/2)` (`dPss <= 0`), almost exactly cancelling the IPC loss (`-0.19..-1.95 T`). Looser Goldilocks points (`t = 6..7` + `L3 STG.NA.EL 0.5/1.0`) sweep `2p` Pure screens (`+0.33..+0.98 T`), but wash out to noise / fail `#491` `dPss <= 0` in soaked `4p` Pure and Full-VNNI confirmatory tests.

### 20.3 Complete Full-Solver `2^22` Soaked `400 W` `h100-nvl-vm-1` Screen & Confirmatory Table (Waves 1–5 + Confirmatory, `68` Zero-Spill `sm_90a` `C751=0` Binaries, `100%` Bit-Exact + CPU `tpow-kat`, Directly vs `da07031`)

| Candidate (`l12_44 / l34_44`, `0` spills, `0` C751) | Mode (Pairs, Temp) | `med / mean dTOPS` (Wins) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | Verdict (`#491` Gate) |
|---|---|---:|---:|---:|---:|---:|---|
| **Tight-Lag Mechanism I (`cons_done @ t=2..6`) & Mechanism II (`l2_prog`/`l4_prog`)** | | | | | | | |
| `w1_l12_cd5` / `cd5_ns128` (`L12 t=5 NS=0 / 128`) (`156/165`) | Pure (`2p, 67–70 C`) | `+0.282 (2/2)` / `+0.542 (1/2)` | `+0.40 / +0.59` | `-0.03 / +0.09` | `-0.05 / +0.15` | `-0.0001 / -0.0000` | sub-noise |
| `w2_l12_cd4` / `w1_l12_cd3_r0w14` (`L12 t=4 / t=3 R0W14`) (`157/165`) | Pure (`2p, 68–69 C`) | `-0.522 (0/2)` / `-0.810 (1/2)` | `+1.39 / +1.28` (`2/2`) | `+0.05 / -0.06` | `-0.96 / +0.61` | `-0.0013 / -0.0015` | dead-end (jitter stall) |
| `w1_l12_p8_w13` / `p10_r0w14` (`Mid l2_prog @ 8 / 10`) (`158/165`) | Pure (`2p, 67–70 C`) | `-0.508 (0/2)` / `-0.568 (0/2)` | `+0.13 / +0.66` | `-0.15 / -0.05` | `+0.52 / -0.62` | `-0.0005 / -0.0009` | dead-end (`Mid` misses `SR`) |
| `w2_l12_sr_p7` / `p8` / `p9_w14` (`SideReg l2_prog @ 7/8/9`) (`157..158/165`) | Pure (`2p, 68–70 C`) | `+0.041 / -0.190 / -0.262` | `-0.74 / +1.08 / +1.16` | `-0.01 / -0.03 / -0.14` | `-0.92 / +0.39 / +0.38` | `+0.0005 / -0.0009 / -0.0010` | dead-end (TDP rebound) |
| `w1_l34_cd5` / `w2_l34_cd5_el` (`L34 t=5 EF / EL1.0`) (`158/165`) | Pure (`2p, 68–70 C`) | `-1.118 (0/2)` / `-0.459 (0/2)` | `+0.99 / -0.29` | `-0.03 / +0.08` | `-0.10 / +0.00` | `-0.0015 / -0.0001` | dead-end (`t=5` too tight) |
| `w1_l34_p8_w13` / `w2_l34_p6_ns64` / `w3_l34_c0p6_ns64` (`L4 prog`) (`158/166..168`) | Pure (`2p, 69–70 C`) | **`-1.952 / -1.612 / -0.734`** (`0/2`) | `+2.58 / +1.32 / -1.28` | `-0.09 / -0.04 / +0.16` | `+0.02 / +0.48 / -0.06` | `-0.0032 / -0.0021 / +0.0004` | dead-end (coupling stall) |
| `w1_both_cd5` / `w4_both_cd7` (`L12+L34 t=5 / t=7 EF`) (`156..158/165`) | Pure (`2p, 68–70 C`) | `+0.332 (2/2)` / `+0.550 (1/2)` | `+1.19 / -1.02` | `-0.07 / +0.03` | `+0.33 / +0.05` | `-0.0006 / +0.0011` | sub-noise / `dPej > 0` |
| **Tight-Lag + `L1` `Y1` Eviction Shields & Staggered `K_wait`** | | | | | | | |
| `w3_l12_srp7_{en10,el10,ef05}` (`USEL` `L1` shield + `srp7`) (`158/165`) | Pure (`2p, 68–70 C`) | `-2.672 / -0.674 / -0.105` (`0/2`) | `-0.67 / +0.20 / +2.20` | `-0.03 / +0.13 / -0.18` | `+0.30 / -1.62 / +0.18` | `-0.0014 / -0.0006 / -0.0016` | dead-end (`W` cliff + `USEL`) |
| `w4_l12_cd6_br_{el10,ef05}` (zero-`USEL` branch epi + `cd6`) (`159/165`) | Pure (`2p, 66–70 C`) | `-0.636 (1/2)` / `-0.307 (1/2)` | `+0.81 / -0.82` | `-0.13 / +0.04` | `+0.11 / +0.51` | `-0.0010 / +0.0004` | dead-end (`W` cliff) |
| `w4_l12_kw_stg1` (`c0@13, c1@11, c2@9, c3@7` staggered) (`161/165`) | Pure (`2p, 70 C`) | **`-1.777`** (`0/2`) | `-1.73` | `-0.06` | `-0.33` | `-0.0001` | dead-end (`X1` desync) |
| **Goldilocks `t=6..7` + `L3` `EL/EN` Leads & Dual-Mode Confirmatory** | | | | | | | |
| `w1_l12_cd6` (`L12 t=6`) (`157/165`) | Pure (`2p`) / **VNNI (`2p`)** | `+0.334 (2/2)` / **`-0.816 (1/2)`** | `+0.57 / +1.23` (`4/4`) | `-0.01 / -0.15` | `-1.07 / -1.21` | `-0.0002 / -0.0014` | **FAILS VNNI `dTOPS > 0`** |
| `w3_l34_cd7_ns512_el` (`L34 t=7 EL 1.0`) / `w4_l34_cd7_ns512` (`EF`) (`158/165`) | Pure (`2p, 69–70 C`) | `+0.975 (2/2)` / `+0.221 (1/2)` | `+0.13 / +0.00` | **`+0.10`** / `-0.12` | `+0.08 / +0.60` | `+0.0006 / +0.0002` | `EL1.0` fails `dPss<=0` |
| `w5_l34_cd7_el05` (`L34 t=7 EL 0.5`) (`158/165`) | Pure (`2p` + **`4p` conf**) | `+0.441 (2/2)` / **`+0.333 (+0.101 mean, 3/4)`** | **`+1.02` (`4/4`)** | `-0.21` / **`+0.08`** | `-0.54` / **`+0.08`** | `-0.0002 / -0.0006` | **FAILS `4p` Pure `dPss,dPej<=0`** |
| `cand_l34_cd7el05_vnni` (`L34 t=7 EL 0.5`) (`158/165`) | **VNNI (`2p, 63–66 C`)** | **`-0.918`** (`1/2`) | `-4.39` (`0/2`) | **`+0.25`** (`0/2`) | `-0.38` | `+0.00236` | **FAILS VNNI (`CPUmax 1.9701`)** |
| `w5_combo_cd6_cd7el05` (`L12 t=6 + L34 t=7 EL 0.5`) (`157/165`) | Pure (`2p`) / **VNNI (`2p`)** | `+0.638 (2/2)` / **`+0.097 (1/2)`** | `+1.04 / +0.76` (`4/4`) | `-0.04 / -0.05` | `+1.05 / -0.22` | `-0.0003 / -0.0005` | **sub-noise (`+0.008%` VNNI)** |
| `w5_combo_cd6_cd7{en10,el10,_ph0}` (`157/163..165`) | Pure (`2p, 68–70 C`) | `+0.679 (2/2) / -0.086 / +0.211` | `+0.71 / +0.80 / +0.79` | `+0.26 / -0.02 / +0.22` | `-0.05 / +0.20 / -0.54` | `-0.0000 / -0.0006 / -0.0004` | fails `dPss<=0` / flat |

- **Verdict (`da07031` Held Untouched; `tpow_solver.cu` Byte-Identical to `4e7323d`)**: Together with §17 (kernel/epilogue closure), §18 (L2 policy/Persisting closure), and §19 (pacemaker work-stealing closure), §20 closes the final schedule/lag/elasticity axis of the `66:66` Split-`uGPU` `R = 2` ring architecture. Because `Y1` (`3.0 MiB`) + `Y2` (`3.0 MiB`) + `X1` (`3.0 MiB`) = `9.0 MiB > 3.75 MiB` `evict_first` way during `L2`'s `40 us` read window while `W1 + W2 = 32 MiB` blocks promoting `Y1` out of `EF`, no lag or hint change can recover the remaining `L12` ring leak; future `+5..+15 TOPS` breakthroughs require a fundamentally new macro-dataflow or algorithmic MAC/memory energy reduction.

---

## 21. `TPOW_USE_SAT = 0` Full `32`-Bit `kOffset` Silicon Power Curve, `f03f2db` (`800a729`) Attribution, & `Dual-ParC4` Closure (`carbon-sat0-power`, 2026-12-20)

### 21.1 Decomposing `f03f2db` (`800a729`): Why Live Yukon Jumped `354.09 -> 370.30 W` (`+4.3 TOPS`) & Why `0x002a8000u` Beats `0x00140000u`
- **`f03f2db` (`800a729`, `1,285.687 TOPS`) Bundled Four Changes**: (1) online `4`-SM `L0 (embed) -> L1||L2` (`Front=true`) + removal of `TPOW_PIPE_PHASE_CYC = 20000u` consumer phase stagger, (2) `4`-empty-barrier `KREUSE` fix, (3) `TPOW_USE_SAT = 1 -> 0` (plain modulo-`2^32` `wgmma.s32.s8.s8` without `.satfinite`), and (4) `TPOW_KOFFSET = 0x00140000u -> 0x002a8000u` (`0b0010_1010_1000_0000_0000_0000`, `4` alternating bits `{21, 19, 17, 15}` = `2,785,280`).
- **`.satfinite` (`SAT=1`) vs Plain Accumulation (`SAT=0`) Is `~0.0 W` / `~0.02%` Flat**:
  - `cuobjdump -sass` on `sm_90a` (`CUDA 13.4.92`) verified `IGMMA.64x256x32.S8.S8` (`SAT=0`) and `IGMMA.64x256x32.S8.S8.SAT` (`SAT=1`) compile to **100% identical PC offsets, dual-issue control words, and register counts** (`l12<4,4,true>=R157`, `l12<4,2,true>=R158`, `front_side=R161`, `l34<4,4,true>=R163`, `l34<1,2,true>=R168`, all `STACK:0`). Because `|dot| <= 2^26` never approaches `±2^31`, Hopper's post-CPA saturation clamp multiplexer experiences zero sign-overflow transitions at `kOffset >= 0x002a8000`:
    - `64`-SM iso-`1,605.0 MHz` ABA (`stage0_probe_nvl.log`, Job `8715`): `SAT=1 - SAT=0 @ 0x002a8000` = **`-0.21 W` (`-0.25 mJ/TOP`)**.
    - Soaked `400 W` `h100-nvl-vm-1` `2^22` full-solver ABBA (`w1_sat1_2a8000_pure` vs `ctrl_800a729_pure`, Job `8727`): **`med_dTOPS = +0.224` (`1/2`: `-0.118, +0.565`, `+0.018%`), `dPss = +0.09 W`, `dPej = -1.27 W`**.
    - Per-layer `SAT=1` re-enablement also fails to beat `SAT=0`: `TPOW_SAT_HEAD=1` (`w1_sat_head1_pure`, Job `8775`) = **`-0.235 T (1/2, dSMm -0.85 MHz 0/2)`**; `TPOW_SAT_L0=1` (`w1_sat_l01_pure`, Job `8817`) = **`-0.633 T (1/2, dEff -0.00184)`**.
  - **Attribution of the `354.09 -> 370.30 W` (`+16.21 W`) Yukon Board-Power Jump**: Caused by eliminating the standalone `132`-SM `embed_panel_v4` + `6.34 GiB` `X1` HBM3 round-trip + `20,000`-cycle consumer phase stagger and running `4`-SM online `L0` + unthrottled consumer `mbarrier.try_wait` continuously across the `L1||L2` pass (higher active SM/TC duty cycle, not higher energy per MAC).
- **Why `0x002a8000u` Beats `0x00140000u` Inside `800a729`**:
  - Earlier microbenchmarks (§11) looped `1–3` `K=128` panels (`3.27–5.65×` ballistic excursion inflation). Using **`16` distinct `A_p × B_q` `K=256` pairs in `224 KiB` SMEM** (`true K = 4096`, exact $\sigma_1 \approx 49,432$, $\sigma_{\text{full}} \approx 349,536$) plus `KOFF_DUAL` (`50/50 mov + lop3.b32`) exposed two real silicon effects (`Job 8715` Part 3A & `Job 8727`):
    1. **`0x00100000` (`2^20`) Borrow Cliff + `KOFF_DUAL` `lop3` Bus Toggle (`+2.30 W` / `+2.74 mJ/TOP`)**: `0x00140000` (`1,310,720`) sits only `+262,144 = 0.75\,\sigma_{\text{full}}$ above `0x00100000` (`0x00140000 - 262,145 = 0x000FFFFF` ripples bits `18..20` on ~45% of walks) and costs **`+2.30 W` (`+2.74 mJ/T`) MORE** than `0x002a8000` under `L4+head`'s `KOFF_DUAL` refill (`w1_sat0_140000_pure`: `P1 -0.227 T, dSMm = -1.90 MHz`).
    2. **Bit-15 Single-Step Carry Arrest (`32,768 \approx 0.66\,\sigma_1$)**: `0x002a8000` sits `+688,128 = 1.97\,\sigma_{\text{full}}$ above `0x00200000` (`< 2.5%` cliff crossing) AND includes bit 15 (`32,768`) to arrest first-step `K=32` carries; dropping bit 15 (`0x002a0000`, `3` bits) costs **`+1.01 W` (`+1.20 mJ/T`)** under `KOFF_DUAL` and loses **`-0.393 TOPS (0/2: -0.455, -0.332)`** in soaked `2^22` ABBA (`Job 8764`).

### 21.2 Stage-0 `43`-Point True-`K=4096` `SAT=0` Full `32`-Bit `kOffset` Silicon Power Curve (`NVIDIA H100 NVL`, `400 W`, `64`-SM Iso-`1,605.0 MHz`, Edge-Synced GSP Millijoules, `Job 8715`)
- **Bit-Exactness (`Part 1`)**: **`38 / 38`** `32`-bit `(kOff_even, kOff_odd)` configurations under `SAT=0` (`wgmma.mma_async.sync.aligned.m64n256k32.s32.s8.s8`) passed `100%` bit-exact (`0 / 49,152` diffs vs `int64_t` reference, including `|dot| = 2^26` and unsigned wrap across `0x7FFFFFFF <-> 0x80000000`).

| `kOffset` (`SAT=0`, `true K=4096`, `BATCH=8`) | Pop | Wave-1 `dW` vs `0x002a8000` | 2-Wave Reversed `dW` | `132`-SM `400 W` Shootout (`dTOPS` / `dfeff`) | Silicon Carry-Chain Physics |
|---|---:|---:|---:|---:|---|
| **`0x00000000` (`zero`)** | `0` | **`+16.33 W`** (`389.32 mJ/T`) | — | — | `0 <-> -1` ripples all `32` sign-extension bits every step |
| **`0x80000000` (`MSB=1` zero analogue)** | `1` | **`+15.48 W`** (`386.23 mJ/T`) | — | **`-49.58 T` (`-51.8 MHz`)** | **`0x80000000 - 1 = 0x7FFFFFFF` ripples ALL `32` bits (`0..31`)!** |
| `0x40000000` (`2^30`) / `0xC0000000` (`b30,31`) | `1 / 2` | **`+14.80 W` / `+13.21 W`** | — | — | `2^30 - 1 = 0x3FFFFFFF` (`31`-bit borrow cascade) |
| `0x01000000` / `0x02000000` / `0x00800000` (`1` bit) | `1` | `+7.34 / +6.94 / +6.74 W` | — | — | Single high `2^k` bit leaves `23..25` trailing `0` bits to borrow-ripple |
| `0x00200000` (`2^21`) / `0x7FC00000` / `0xFFE00000` | `1..11` | `+5.04 / +4.69 / +4.13 W` | — | — | `21–22` trailing `0` bits (`2^21 - 1 = 0x001FFFFF` borrow cascade) |
| `0x00240000` / `0x00400000` / `0x00300000` | `1..2` | `+3.74 / +3.71 / +2.74 W` | — | — | Sparse `18..22` bits without alternating carry arresters |
| **`ALT(0x2a8000, 0xFFD58000)` / `ALT(0x2a8000, 0x154000)`** | `4..14` | **`+5.21 W` / `+2.13 W`** | — | — | **Alternating `(even, odd)` toggles shared RF/TC/IMAD buses!** |
| `ALT(0x2a0000, 0x150000)` / `ALT(0x2a8000, 0x802a8000)` | `3..5` | `+1.57 W` / `+0.52 W` | — | — | Even `1`-bit `MSB` alternation between `c[2k], c[2k+1]` burns `+0.52 W` |
| `0x80140000` / `0x00340000` / `0x002aa000` / `0x00280000` | `2..5` | `+1.76 / +1.59 / +1.53 / +1.21 W` | — | `-3.90 / -6.74 T` | Suboptimal mid-band spacing / thermal drift (`Wave-1` `65->64 C`) |
| `0x00180000` / `0x00540000` / `0x004a8000` / `0xFFD58000` | `2..14` | `+1.00 / +0.97 / +0.90 / +0.68 W` | — | `+2.58 T (+2.23 W)` / `+7.28 T (+6.05 W)` | `-0x2a8000` (`14` ones in `15..31`) draws `+6.05 W` @ `132`-SM |
| **`0x002a8000` (`f03f2db` control, `alt 15..21`)** | **`4`** | **`0.00 W` ref (`370.94 mJ/T`)** | **`0.00 W`** | **`0.00 T` (`0.0 MHz`)** | **`1.97\,\sigma_{\text{full}}$ guard + `{21,19,17,15}` carry arrest** |
| `0x00100000` / `0x002c0000` / `0x002aaaaa` / `0x00554000` | `1..11` | `-0.18 / -1.40 / -0.08 / +0.01 W` | `+0.54 / +0.01 / -0.03 / -0.10 W` | — | Flat within `±0.10 W` once thermal drift cancels in Wave-2 |
| `0x00555555` / `0x00255555` / `0x00155555` (`alt 0..22`) | `11..12` | `-0.41 / +0.23 / +0.21 W` | `-0.17 / -0.18 / -0.23 W` | — | Bits `0..8` (`< 512 << \sigma_1`) scramble randomly every step (`~0 W`) |
| `0x00140000` (`old SAT=1 base`) / `0x00150000` (`alt 16..20`) | `2 / 3` | `-0.52 / -0.55 W` | `-0.37 / -0.52 W` | `+16.77 T (+8.71 W)` | `0x140000` burns `+2.30 W` in `KOFF_DUAL`; `0x150000` `+0.59 W Pej` full |
| `0x802a0000` / **`0x802a8000` (`MSB=1 + 0x2a8000`)** | `4 / 5` | `-0.76 / -1.77 W` | `-0.52 / -0.91 W` | `+1.73 T (+0.97 W)` | Cool in pure WGMMA, **but `+0.34 W dPss / -5.23 MHz` in full solver** |
| **`0x002aaa00` (`alt 9..21`, low-bit carry arrest)** | **`7`** | **`-1.45 W` (`368.09 mJ/T`)** | **`-0.85 W`** | — | Best Stage-0 (`-0.10 W dPss` Pure), **flat `+0.025 T` Full-VNNI** |

### 21.3 Target #2 & #3 `WGMMA` Operand Graph, `L5`/`L0` `kOffset`, & `Dual-ParC4` 6-Axis Audit (`Job 8715`)
- **`B`-Row Toggle Decomposition & Swizzle Invariance Under `SAT=0 + 0x002a8000` (`Part 3A–3B`, `64`-SM NVL)**:
  - `clq_4 = -78.87 W` (`-94.01 mJ/T`), `clq4_mod8 = -111.34 W` (`-132.72 mJ/T`), `iq_{01,12,23,30} = {-19.97, -18.94, -20.37, -18.69} W`, `perm_rot1 = -26.87 W` (`-32.03 mJ/T`); `SW_A=64, SW_B=32` beats `(128,32)` by **`-1.34 W`** and `(64,64)` by **`-0.66 W`** — **100% invariant** to `TPOW_USE_SAT`.
- **`L5` (`RS-WGMMA + 16× REDG.E.ADD`) & `L0` (`U8xS8` `K=64`) Non-Zero `kOffset` Traps (`Part 3C–3D` & `Jobs 8743, 8817`)**:
  - `L5`: Isolated `RS-WGMMA` saves `-14.92 W` at `kHeadOffset = 0x000a8000u` (`0.19%` of solver MACs = `-0.03 W` chip-wide), **but** biasing `16` L2 `REDG.E.ADD` tiles forces `201.3 MiB` `S.part` to accumulate carries through bits `15..23` on every HBM3 read+zero pass, monotonically increasing full-solver energy (`0x00054000u`: `dPej = +0.57 W 0/2`; `0x000a8000u`: `dPej = +1.10 W 0/2`). Keep `kHeadOffset = 0`.
  - `L0`: Setting `ACC_OFFSET = 0x002a8000` or `0x00555555` adds `128` `MOV`s before only `2` `K=32` `U8xS8` WGMMAs, costing **`+90.36 / +93.98 mJ/TOP`**. Keep `ACC_OFFSET = 0`.
- **`Dual-ParC4 + Par32-D4` 6-Axis Hamming Audit (`parc4_audit`, `G = 4096`, `4` layers)**:
  - Baseline `PARC4=2` (`SYM 1:1:1:1, K=12, R=11`) runs in **`1.278 ms`** with `H01=16,096.5, H12=16,098.7, H23=16,102.6, H30=16,141.3, Hrot1=16,236.8, Hid=16,344.5` (`Model_dW = -2.312 W`) because `d4_par32_init_kernel` already orients every quad over $D_4$ using `32:23:30:0`. Switching quad formation to `ASYM 10:9:10:7 FULL K=12..16 R=11..13` shifts `Model_dW` by only `-0.005 W` (`-2.317 W`) for `+0.231..+0.675 ms` (`w1_parc4_asym1_f_pure`: **`-0.300 T 1/2`**).

### 21.4 Complete Full-Solver `2^22` Soaked `400 W` `h100-nvl-vm-1` ABBA Closure (`34` Zero-Spill `sm_90a` `C751=0` Binaries, `25/25` `43/43` + `20`-Bundle `2.03M` Bit-Exact + CPU `tpow-kat` PASS, Directly vs `800a729` = `f03f2db`, Jobs `8727..8865`)

| Candidate (`C751=0, STACK:0`, vs `800a729`) | Mode (Pairs, Temp) | `med / mean dTOPS` (Wins) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | Verdict (`#491` & Rule #6) |
|---|---|---:|---:|---:|---:|---:|---|
| **`f03f2db` Factorial & Per-Layer `TPOW_USE_SAT`** | | | | | | | |
| `w1_sat1_2a8000_pure` (`SAT=1` all layers, `0x2a8000`) | Pure (`2p, 69–70 C`) | `+0.224` (`1/2`) | `-0.59` (`1/2`) | `+0.09` (`1/2`) | `-1.27` (`2/2`) | `+0.00056` | flat (`+0.018%`, `SAT` neutral) |
| `w1_sat0_140000_pure` (`SAT=0, 0x00140000` old base) | Pure (`1p+, 70 C`) | **`-0.227`** (`P1`, `P2 ~-0.77`) | **`-1.90`** | `+0.06` | `-1.39` | `+0.00115` | loses (`+2.30 W` in `KOFF_DUAL`) |
| `w1_sat_head1_pure` (`TPOW_SAT_HEAD=1` only) | Pure (`2p, 70 C`) | `-0.235` (`1/2`) | `-0.85` (`0/2`) | `-0.03` (`1/2`) | `-1.65` (`2/2`) | `+0.00042` | loses (`SAT=0` better in `L5`) |
| `w1_sat_l01_pure` (`TPOW_SAT_L0=1` on `4`-SM `embed`) | Pure (`2p, 70 C`) | **`-0.633`** (`1/2`) | `+2.03` (`2/2`) | `-0.20` (`2/2`) | `-1.31` (`2/2`) | **`-0.00184`** | loses (`SAT=0` better in `L0`) |
| **Full `32`-Bit `SAT=0` `TPOW_KOFFSET` Sweep & Dual-Mode Confirmatory** | | | | | | | |
| `w1_koff_802a8000_pure` (`0x802a8000u`, `MSB=1+2a8k`) | Pure (`2p, 70 C`) | `+0.176` (`1/2`) | **`-5.23` (`0/2`)** | **`+0.34` (`0/2`)** | `+0.07` (`1/2`) | `+0.00371` | **FAILS `dPss <= 0`** (`b31=1` IMAD/RF) |
| `w1_koff_2a0000_pure` (`0x002a0000u`, drops bit 15) | Pure (`2p, 70 C`) | **`-0.393`** (`0/2`) | `-0.08` (`1/2`) | `-0.06` (`2/2`) | `+0.56` (`1/2`) | `-0.00022` | loses (`b15` arrest is active!) |
| `w1_koff_540000_pure` (`0x00540000u`, `alt 18..22`) | Pure (`2p, 70 C`) | **`-0.609`** (`0/2`) | `-0.39` (`1/2`) | `-0.09` (`1/2`) | `-0.27` (`1/2`) | `-0.00017` | loses (`0/2`) |
| `w2_koff_2aa800_pure` (`0x002aa800u`, `6b alt 11..21`) | Pure (`2p, 69–70 C`) | `-0.175` (`1/2`) | `-0.31` (`1/2`) | **`+0.22` (`0/2`)** | `-0.68` (`1/2`) | `+0.00009` | **FAILS `dPss <= 0`** |
| `w1_koff_2aaa00_pure` / `w2_koff_2aaa00_vnni` (`7b alt 9..21`) | Pure (`2p`) / **VNNI (`2p`)** | `+0.313 (1/2)` / **`+0.025 (1/2)`** | `+0.53 / -0.87` | `-0.10 / -0.03` | `-0.14 / -0.37` | `-0.0002 / +0.0006` | **flat (`+0.002%` VNNI, `CPU 1.9688`)** |
| `w2_koff_155400_pure` / `w4_koff_155400_fvnni` (`6b alt 10..20`) | Pure (`2p`) / **VNNI (`2p`)** | `+0.417 (2/2)` / **`-0.524 (1/2)`** | `+0.48 / +0.49` | `-0.04 / +0.06` | **`+0.77 (0/2)`** / `-0.48` | `-0.0000 / -0.0007` | **FAILS Pure `dPej<=0` & VNNI `dTOPS`** |
| `w1_koff_150000_pure` / `w2_koff_150000_vnni` (`3b alt 16..20`) | Pure (`2p`) / **VNNI (`2p`)** | `+0.296 (2/2)` / `+0.295 (2/2)` | `+0.84 / +0.96` | **`+0.05`** / `-0.17` | **`+0.59`** / `-0.76` | `-0.0004 / -0.0005` | **FAILS Pure `dPss,dPej<=0` (`+0.023%`)** |
| **`L5` Non-Zero `kHeadOffset`, Target #2 Micro-Knobs, & Target #3 `Dual-ParC4` / `W0`** | | | | | | | |
| `w2_head_koff_54_pure` / `w1_head_koff_a8_pure` (`L5 0x54k / 0xa8k`) | Pure (`2p, 70 C`) | `+0.059 (1/2)` / `-0.164 (1/2)` | `+0.97 / +0.53` | `+0.22 / +0.02` | **`+0.57 / +1.10` (`0/4`)** | `-0.0006 / -0.0005` | **FAILS `dPej <= 0`** (`REDG` carry) |
| `w3_hms48_pure` / `w3_hms16_pure` (`HEAD_MOV_SPLIT=48 / 16`) | Pure (`2p, 70 C`) | **`-1.355` / `-0.833`** (`0/2`) | `+2.45 / -0.51` | `-0.25 / +0.10` | `-0.11 / +0.48` | `-0.0026 / -0.0002` | loses (`MOV_SPLIT=32` exact peak) |
| `w3_rfbs0_pure` (`TPOW_RF_BANK_SWAP=0` under `SAT=0`) | Pure (`2p, 70 C`) | **`-1.363`** (`0/2`) | `+1.72` (`2/2`) | `-0.18` (`2/2`) | `+0.56` (`0/2`) | **`-0.00214`** | loses (`RF_BANK_SWAP=1` saves `+1.36 T`) |
| `w1_parc4_asym1_f_pure` (`PARC4=3 + ASYM 10:9:10:7`) | Pure (`2p, 70 C`) | `-0.300` (`1/2`) | `+0.15` (`1/2`) | `-0.05` (`1/2`) | `+0.48` (`1/2`) | `-0.00031` | loses (`+0.23 ms` > `-0.005 W`) |
| `w1_emb54_pure` (`TPOW_PARC4_EMB_PAIRS=54`) | Pure (`2p, 70 C`) | `+0.364` (`1/2`) | `+1.06` (`1/2`) | `-0.10` (`1/2`) | **`+0.20`** (`1/2`) | `-0.00047` | mixed `1/2`, fails `dPej <= 0` |
| `w1_w0_d4full_pure` (`W0 Par32-D4 SUBG=0 R=8`) | Pure (`2p, 70 C`) | **`-0.389`** (`0/2`) | `-0.20` (`1/2`) | `-0.09` (`1/2`) | **`+0.53` (`0/2`)** | `-0.00013` | loses (`W0` is `<1.6%` of MACs) |

- **Verdict (`800a729` = `f03f2db` Held Untouched; `0` Solver Code Edits Under `#491` & `AGENTS.md` Rule #6)**: `f03f2db`'s `TPOW_USE_SAT = 0 + TPOW_KOFFSET = 0x002a8000u + kHeadOffset = 0 + ACC_OFFSET = 0 + HEAD_MOV_SPLIT = 32 + RF_BANK_SWAP = 1 + PARC4 = 2` is already at the exact Hopper `sm_90a` silicon power optimum within `±0.10 W` (`±0.02%` TOPS). Do NOT re-sweep `32`-bit `kOffset`, per-layer `SAT`, `L5`/`L0` `kOffset`, alternating `(even, odd)` `kOffset`, or `Dual-ParC4` cycle weights.

## 22. `Y2 -> X3` (`550 GiB/trial` HBM3) Exact Counterfactual Ceiling, Belady `64 MiB > 60 MiB` Single-Pass `4`-Layer Lower Bound & Silicon Proof, and Post-`0f30665` Macro Closure (`carbon-y2x3-4layer-macro`, 2026-12-21, atop `0f30665`, `0` solver edits)

### 22.1 Stage-0 Non-`X1/Y1/Y3` Macro-Roofline Counterfactuals on `0f30665` (`400 W` `h100-nvl-vm-1`, `1p` `2^22` NO-SHA ABBA, Job `9056`)

| Counterfactual (`C751=0, STACK:0`, vs `0f30665` `ctrl_pure`) | Traffic Delta | Temp | `med_dTOPS` | `ddt` (ms) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | Physical Attribution |
|---|---|---|---:|---:|---:|---:|---:|---:|---|
| **`cf_y2x3_tiny`** (`Y2` W + `X3` R aliased to same `1.5 MiB` L2 buf) | **`-550 GiB/trial`** (`-6.0 MiB/strip`) | `67–68 C` | **`+10.965`** | **`-60.13`** | **`+15.25`** | `-0.05` | `-0.27` | `-0.00262` | **True `L2 -> L3` HBM3 round-trip ceiling (`1.828 T / (MiB/strip)`)** |
| **`cf_x3_tiny`** (`X3` R aliased to `1.5 MiB` L2 buf w/ random data) | **`-275 GiB/trial`** (`-3.0 MiB/strip` R) | `65–66 C` | **`+5.821`** | `-31.90` | `+11.29` | `-0.00` | `-0.30` | `-0.00351` | `L3` `X3` HBM3 read ceiling |
| Implied `Y2` write + `L12` `EF` relief (`cf_y2x3_tiny - cf_x3_tiny`) | **`-275 GiB/trial`** (`-3.0 MiB/strip` W) | `66–68 C` | **`+5.144`** | `-28.23` | `+3.96` | `-0.05` | `+0.03` | `+0.00089` | `L2` `Y2` HBM3 write + `L12` `3.75 MiB` `EF`-way relief |
| `cf_y2_tiny` *(artifact: `Y2` W `1.5 MiB`, `99.98%` of `X3` stays `0`)* | `-275 GiB/trial` + `X3=0` | `61–64 C` | *(+66.978)* | *(-348.83)* | *(+83.49)* | *(-1.59)* | *(-2.05)* | *(-0.00897)* | **Artifact**: zeroed `X3` collapses `L3` WGMMA toggle power |
| **`cf_spart_tiny`** (`S.part` `1.5 MiB` + skip `head_digest`) | `-16.9 GiB/trial` + `0` `head_digest` | `68–69 C` | **`+3.552`** | `-19.64` | `+0.59` | `+0.22` | `+0.99` | `+0.00209` | Total `S.part` + `head_digest` ceiling |
| **`cf_nodig`** (keep `201 MiB` `S.part`, skip `head_digest` only) | `-8.5 GiB/trial` + `0` `head_digest` | `69 C` | **`+2.933`** | `-16.29` | `+2.23` | `-0.18` | `+0.87` | `+0.00054` | `82.6%` is `head_digest`; `S.part` `REDG` HBM3 alone = **`+0.619 T`** |

### 22.2 Belady `64 MiB > 60 MiB` (`32 MiB > 30 MiB/uGPU`) Conservation Law & Bit-Exact `4`-Layer Belady-Snake Silicon Proof
1. **Closed-Form Belady MIN Lower Bound on `60 MiB` (`2 × 30 MiB`) Hopper**:
   - Because each hidden GEMM reduction ($K = 4096$) requires all `4,096` input channels before producing any output byte, `L1` and `L3` must reference all `16.0 MiB` of `W1` and `W3` on every $R$-strip macro-step, while `L2` and `L4` must reference both `8.0 MiB` column-halves (`16.0 MiB`) of `W2` and `W4` while holding $R$ strips (`3.0R MiB`) of `Y1` and `Y3` live across the `2` `N`-passes. Notice that `32`-SM (`2 × Main<4,4> × 2` passes = `4` cluster-tiles) reads the **exact same `X` L2->SMEM bytes (`12 MiB/strip`)** as `64`-SM (`4 × Main<4,4> × 1` pass = `4` cluster-tiles) (`0.00 mJ` extra `X` L2 read energy) and `R = 1` Belady-Snake (`(s, h) -> (s, h^1) -> (s+1, h^1)`) preserves **`87.5%` of `KREUSE`** (`224` vs `256 KiB/iter` via alternating `reuse_x` and `reuse_w`).
   - However, on each `30.0 MiB` `uGPU` L2 (`W1+W2 = 32.0 MiB` on `uGPU_A`, `W3+W4 = 32.0 MiB` on `uGPU_B`, plus `3.0R + 2.5 MiB` live rings), Belady's MIN theorem enforces a strict lower bound on HBM3 misses per strip for **any** replacement policy and **any** $R \ge 1$:
     $$\text{HBM3}_{\text{1-Pass 4-Layer}}(R) \;\ge\; 2 \times \frac{(32.0 + 3.0R + 2.5) - 30.0}{R} \;=\; 6.0 + \frac{9.0}{R}\text{ MiB/strip} \;>\; 6.03\text{ MiB/strip (2-Pass } Y_2 \to X_3\text{)}.$$
     At $R = 1$, $W_2 + W_4$ reloads (`~16.0 MiB/strip` = `1.47 TiB/trial`) move **`2.67×` more HBM3 bytes** than `2-Pass`'s `Y2 -> X3` (`6.03 MiB/strip` = `550 GiB/trial`).
2. **Full-Solver `100%` Bit-Exact Silicon Verification (`p4l_snake_{el,en}_pure`, `C751=0`, `4layer_main:R168, mid:R160, side:R166, STACK:0`, `43/43` + `20`-Bundle `2.03M` Bit-Exact + CPU `tpow-kat` PASS, Jobs `9234`, `9294`)**:

| Candidate (`C751=0, STACK:0`, vs `0f30665`) | Hardware & Mode (Pairs, Temp) | `med_dTOPS` (Wins) | `ddt` (ms) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | Verdict |
|---|---|---:|---:|---:|---:|---:|---:|---|
| **`p4l_snake_el_pure`** (`1`-Pass `4`-Layer, `W1..W4 EL`, `0` `Y2/X3` HBM3) | `700 W` SXM Pure (`1p, 60–64 C`) | **`-169.150`** (`0/1`) | `+592.06` | **`-50.34`** | `+1.53` | `+8.98` | `-0.06883` | **CLOSED** (`W1..W4` `EL` thrash) |
| **`p4l_snake_en_pure`** (`1`-Pass `4`-Layer, `W1,W3 EL + W2,W4 EN`) | `700 W` SXM Pure (`1p, 62–64 C`) | **`-160.341`** (`0/1`) | `+560.59` | **`-46.90`** | `+1.27` | `+4.13` | `-0.06586` | **CLOSED** (`+8.81 T` over `EL` confirms `W` miss) |
| **`p4l_snake_en_pure`** (`1`-Pass `4`-Layer, `W1,W3 EL + W2,W4 EN`) | **`400 W` NVL Pure (`1p, 69–70 C`)** | **`-136.756`** (`0/1`) | **`+855.22`** | **`-101.93`** | **`+1.62`** | `+0.17` | **`-0.02892`** | **CLOSED** (`1,313 -> 1,211 MHz` HBM3 power crush) |
| **`w1_act0_b768_pure`** (`BLOCK768` on `S.act[0]` only, rings `BLOCK384`) | **`400 W` NVL Pure (`2p, 70 C`)** | **`-0.207`** (`0/2`) | `+1.16` | `-0.13` | `+0.10` | `-0.10` | `-0.00007` | **CLOSED** (`96 KiB` `BLOCK384` saturates HBM3) |
| **`w1_k{4,12,16}_fp_pure`** (`TPOW_LAYER_BATCH_K = 4 / 12 / 16`) | `700 W` SXM Pure (`1p, 57–58 C`) | **`-19.48 / -5.48 / -2.27`** | `+61.9/+17.3/+7.2` | `-17.0/-5.7/-3.0` | `-0.5/-0.5/+0.9` | `+2.1/-6.2/+5.1` | `-0.0009/+0.0003/+0.0005` | **CLOSED** (`kLayerK = 8` unique optimum) |
| **`w1_front_part_{pure,vnni}`** (`Front=true` on `n_full >= 1` partial bundles) | **`400 W` NVL Pure / VNNI (`2p, 69–70 C`)** | `+0.054 (1/2)` / `+0.172 (1/2)` | `-0.30 / -0.96` | `+0.70 / +0.65` | `-0.00 / -0.27` | `-0.05 / +0.87` | `-0.0004 / -0.0003` | sub-noise (`< 0.014%`, VNNI `dPej +0.87W`) |
| **`w3_nomemset_{pure,vnni}`** (`2×` cross-zeroed `pipe_sync`, `0` `cudaMemsetAsync`) | **`400 W` NVL Pure / VNNI (`2p, 69–70 C`)** | `+0.216 (1/2)` / `+0.062 (1/2)` | `-1.21 / -0.34` | `-2.43 / +0.38` | **`+0.05 / +0.03`** | `+1.54 / -1.47` | `+0.0018 / -0.0002` | sub-noise (`1/2`, fails `dPss <= 0`) |
| **`w3_fppad122_pure`** (`FRONT_PARTIAL + PAD122 + SUB_BUNDLE_GRAPHS`) | **`400 W` NVL Pure (`2p, 70 C`)** | `-0.101` (`1/2`) | `+0.56` | `+3.71` | `+0.03` | `-1.11` | `-0.00259` | flat / sub-noise |
| **`w3_combo122_{pure,vnni}`** (`ZERO_MEMSET + FRONT_PARTIAL + PAD122 + SUB_GRAPHS`) | **`400 W` NVL Pure / VNNI (`2p, 69–70 C`)** | `+0.395 (1/2)` / `+0.172 (2/2)` | `-2.20 / -0.96` | `-2.54 / -0.74` | **`+0.19 (0/2)`** / `-0.13` | `+0.01 / -0.99` | `+0.0020 / +0.0006` | **FAILS Pure `dPss <= 0` (`+0.013%` VNNI)** |

- **Verdict (`0f30665` & `c2bb501` Held Untouched; `0` Solver Code Edits Under `#491` & `AGENTS.md` Rule #6)**: `2`-pass `(W1||W2) -> Y2/X3 -> (W3||W4)` with `kLayerK = 8` and `BLOCK384` is provably and empirically Belady-optimal for `64 MiB` hidden weights on Hopper's `2 × 30 MiB` split-`uGPU` L2.

### 22.3 `c2bb501` (`cc8c1ee9` = `1,292.875 TOPS`) 12-Role `CC8_DIAG` Silicon Anatomy & Wave-4 Orthogonal Closures (`Jobs 9495, 9527, 9540, 9603`)
1. **1-Cycle-Accurate Per-CTA-Role Duration on Bundle `5` (`Front = true`, `400 W` `h100-nvl-vm-1` `Job 9603` vs `700 W` `h100-sxm-1` `Job 9495`, `0`-reg SMEM `clock64()` probe)**:
   - **`L12<Front=true>` (`2,112` steps, `400 W` NVL)**: `L1_Main44` (`64` SMs) `104.71..105.36M` cyc; `L2_Main44` (`48` SMs) `105.02..105.53M` cyc (**true pacemaker**); `L2_Mid42` (`8` SMs) `105.21M` cyc (`-318k` cyc = `242 us` slack ahead of `L2_Main44`); `L2_Side12` (`8` SMs) `105.21M` cyc (`-318k` cyc slack); `L0_SupB` `105.41M` cyc; `L0_SupA` `105.19M` cyc (`L0` waits on `L1` `consumed == 16u` credits).
   - **`L34<SwapAB=true>` (`2,049` Main/Mid/SideReg, `2,016` Sup steps, `400 W` NVL)**: `L4_Main44` (`64` SMs) `103.03..103.45M` cyc (**true pacemaker**); `L3_Main44` (`48` SMs) `103.10..103.40M` cyc (`1`-strip pipeline drain ahead of `L4_Main44`); `L3_Mid42` (`8` SMs) `103.25M` cyc (`-196k` cyc = `149 us` slack); `L3_Side12` (`8` SMs) `103.25M` cyc (`-196k` cyc slack); **`L4_SupA` (`2` SMs) `102.06M` cyc (`-1.39M` cyc = `1,054 us` early!)**; **`L3_SupB` (`2` SMs) `101.75M` cyc (`-1.70M` cyc = `1,288 us` early!)**.
2. **Wave-4 Orthogonal Candidates vs `c2bb501` (`ALL C751=0, spills=0, 43/43 + 20-Bundle 2.03M + CPU tpow-kat PASS`)**:

| Candidate (`C751=0, STACK:0`, vs `c2bb501` `ctrl_cc8`) | Hardware & Mode (Pairs, Temp) | `med_dTOPS` (Wins) | `ddt` (ms) | `dSMm` (MHz) | `dPss` (W) | `dPej` (W) | `dEff` | Verdict |
|---|---|---:|---:|---:|---:|---:|---:|---|
| **`cc8_nostart_ungr_pure`** (skip runtime `start_pair` + `3` PCIe D2H/bundle, live B0) | **`400 W` NVL Pure (`2p, 68–69 C`)** | `+0.520` (`2/2`) | `-2.87` | `+0.22` | **`+0.14` (`0/2`)** | `-0.59` | `+0.00022` | **CLOSED** (`+0.04%`, fails `dPss <= 0`; `+3.64 T` SXM disappears under `400 W` cap) |
| **`cc8_nostart_ungr_vnni`** (same in Full-VNNI, `CPUmax = 1.9700`) | **`400 W` NVL VNNI (`2p, 69 C`)** | `+0.414` (`1/2`) | `-2.29` | `+0.52` | **`+0.05` (`1/2`)** | `-1.32` | `-0.00006` | **CLOSED** (`1/2` split, `+0.032%`, fails `dPss <= 0`) |
| **`cc8_route42_pure`** (`PipeRoute42` rank-parity routing on `Mid<4,2>` `L2` & `L3`) | **`400 W` NVL Pure (`2p, 70 C`)** | `+0.454` (`2/2`) | `-2.52` | `+0.06` | `-0.03` (`1/2`) | **`+1.28` (`0/2`)** | `+0.00028` | **CLOSED** (`Mid<4,2>` already `149–242 us` slack; fails `dPej <= 0`) |
| **`cc8_y2_cs_pure`** (`st.global.cs.v4.u32` on `L2` `Y2` `275 GiB/trial` HBM3 stores) | **`400 W` NVL Pure (`2p, 69–70 C`)** | `+0.028` (`1/2`) | `-0.16` | `+0.91` | **`+0.09` (`0/2`)** | `-0.11` | `-0.00060` | **CLOSED** (`STG.E.CS` == `STG.E.NA.EF 1.0` on Hopper HBM3 streaming) |
| **`cc8_nostart_y2cs_{pure,vnni}`** (`NO_RUNTIME_START + Y2_CS`) | **`400 W` NVL Pure / VNNI (`2p, 69–70 C`)** | `-0.119 (1/2)` / **`-0.343 (0/2)`** | `+0.66 / +1.90` | `+1.16 / +1.02` | `-0.09 / +0.09` | `-0.70 / -0.52` | `-0.0009 / -0.0009` | **CLOSED** |
| **`cc8_x3_en_pure`** (`evict_normal` on `L3` `X3` `275 GiB/trial` TMA reads) | `700 W` SXM Pure (`1p, 60–61 C`) | **`-8.675`** (`0/1`) | `+28.40` | **`-8.74`** | `+0.35` | **`+3.92`** | `+0.00033` | **CLOSED** (`X3` `EN` thrashes `16 MiB W3 + 6 MiB Y3_ring`; `EF` mandatory) |
| **`cc8_b0opt_pure`** (Bundle `0` `PipeRoute44` + `t==0` + `DeferredDigest` -> B1 `WG2`) | `700 W` SXM Pure (`1p, 59–60 C`) | **`-0.930`** (`0/1`) | `+3.02` | `+2.40` | `-1.38` | `-2.14` | `-0.00203` | **CLOSED** (`132`-SM `head_digest(0)` `170 us` beats taxing B1 `4`-SM `L0 WG2`) |
| **`cc8_l4sup_pure`** (`15×batch8 + LDS.128 refill4` on `L4 Sup<1,2>`) | `700 W` SXM Pure (`1p, 60 C`) | `-0.383` (`0/1`) | `+1.25` | `+0.25` | `-0.97` | `+1.16` | `-0.00038` | **CLOSED** (`L4_SupA` already finishes `1,054 us` early; matching `231a478c` ordinary `refill4` `-5.14 T` closure) |
| **`cc8_steal2_pure`** (`TPOW_PIPE_SUP_STEAL = 2`: `2,050` Main / `1,984` Sup) | `700 W` SXM Pure (`1p, 59–60 C`) | `-0.065` (`0/1`) | `+0.21` | `-1.56` | `-1.09` | `-0.74` | `+0.00092` | **CLOSED** (`STEAL = 1` already leaves `Sup` `1,054–1,288 us` ahead of `Main<4,4>`) |
| **`cc8_l3t14_pure`** (`L3` `t==14` early `wait_stage(ready+8, 1)` TMA prefetch) | `700 W` SXM Pure (`1p, 59–60 C`) | `+0.118` (`1/1`) | `-0.38` | `-0.37` | `+0.39` | `+2.23` | `+0.00030` | **CLOSED** (sub-noise, `+2.23 W Pej`) |
| **`cc8_defer_graphs`** (`3`-stream CUDA Graph capture w/ mid-bundle `done` event + D2H) | `700 W` SXM Verification | — | — | — | — | — | — | **CLOSED** (mid-bundle D2H inside `3`-stream graph trips `start_pair<true>()` `65,536`-spin timeout; live `run_bundle_direct` already hides `<12 us` host launch behind `80 ms` persistent kernels) |

---

## 23. Hopper `sm_90a` `B`-Operand `K`-Axis (`WGMMA` + `Cluster<4,4>` `W`-TMA), Per-Bit `b0..b7` `N`-Axis Silicon Power Laws, `Dual-ParC4 + Par32-D4` Local-Optimum Closure, & `make_model` NVL Study (`neon-kaxis-perm-power`, 2026-12-21, atop `1a971c1` = `cc8c1ee9`)

### 23.1 Hypothesis & Method
Every channel bijection $P_\ell \in S_{4096}$ simultaneously permutes $W_\ell$'s `N`-axis and $W_{\ell+1}$'s `K`-axis, while $P_0$ permutes $W_0$'s `N`-axis (now running on only `4` slack SMs inside `hidden_pipe_front_side`, `~3%` of die) and $W_1$'s `K`-axis (`64` SMs, `25%` of hidden energy). We ran authoritative bracketed ABA GSP-millijoule probes (`kaxis_power_probe`, `bitpos_probe3`) directly on real **`400 W` `NVIDIA H100 NVL`** (`h100-nvl-vm-1`, `CUDA 13.4.92`, exact `1a971c1` `m64n256k32.s8.s8`, `SW_A=64, SW_B=32`, `BATCH=8`, `KREUSE t^14`, `0x002a8000`) to measure:
1. All `B`-operand `K`-axis strides (`k+1..k+256`, `K_log_q4` = exact `wire::packed` image of logical 4-quads `{4q+0..3} -> {p, p+1, p^16, (p+1)^16}`) in `64`-SM iso-clock `WGMMA`, `112`-SM `Cluster<4,4>` `L2->SMEM` `32 KiB` `W`-TMA (`16 MiB` L2, `12.62 TB/s`), and `132`-SM `400 W` TDP-cap shootout (`Job 9463`).
2. Per-bit `b0..b7` `N`-quad correlation power (`100%` match and realistic `40%` partial match `F40`, `std::mt19937_64` with empirical `ham/B` & `pop/B` audit) at locked `1,605.0 MHz` (`Job 9752`) plus SXM mechanism diagnostics (`bitpos_probe1/2/3`).
3. Exhaustive `Dual-ParC4 + Par32-D4` combinatorial refinements (`mm_diag`, `par32_deg6_lab`, `parc4_deep_lab`) and `make_model` / `W_0` / `Cluster<16>` `Par32-D4` / coalesced `BMMA128` full-solver `400 W` NVL `2^22` ABBA (`Jobs 9892, 9934`).

### 23.2 Stage-0 Hopper `sm_90a` `B`-Operand `K`-Axis Silicon Power Law (`400 W` `h100-nvl-vm-1`, `Job 9463`, ABA `tk=8` vs `RAND`)

| Pattern (`B`-operand `W`, `SW_B=32`) | `64`-SM `WGMMA` `dW` (`1,618.5 MHz`) | `64`-SM `dmJ/T` | `112`-SM `W`-TMA `dW` (`12.62 TB/s`) | `132`-SM `400 W` `dTOPS` (`dfeff`) | Silicon Mechanism |
|---|---:|---:|---:|---:|---|
| **`N_clq4` (`r & ~3`, ref)** | **`-80.33 W`** | **`-94.89`** | **`-43.33 W`** | **`+211.59 T`** (`+204.7 MHz`) | `N`-axis baseline (`N_clq8=-81.06`, `N_all=-113.16 W`) |
| `K_s1` (`k & ~1`) / `K_s2` (`k & ~2`) | `-1.45 W` / `-0.02 W` | `-1.70 / -0.05` | **`-3.27 W` / `-2.78 W`** | `+1.38 T` (`-14.8`) / — | TMA intra-32b-word (`k & ~3`); tiny in `WGMMA` |
| **`K_q1` (`k & ~3`, 4B word)** | `-1.45 W` | `-1.75` | **`-6.79 W`** (`100%` of TMA `K`!) | `+2.54 T` (`+9.7 MHz`) | **100% of `W`-TMA `K` power is intra-32b word (`tma_K_all_1=-7.23 W`)** |
| `K_s4` / `K_s8` | `-0.25 W` / `-0.07 W` | `-0.27 / -0.05` | `+0.10 W` / `+0.54 W` | — | Every TMA `K`-stride `>= 4B` is **`0 W`** |
| **`K_s16` (`k <-> k^16` in `K32`)** | **`-6.80 W`** | **`-8.04`** | `+0.11 W` | **`+21.50 T`** (`+13.0 MHz`) | **Two `16B` halves of `k=32` `WGMMA` time-share physical `B` datapath!** |
| `K_clq8` / `K_clq16` | `-2.74 W` / `-2.60 W` | `-3.27 / -3.09` | `-6.07 W` / `-6.44 W` | — | No `k^16` match -> misses `WGMMA` half-`K32` mux |
| **`K_clq32` (`k & ~31`)** | **`-11.84 W`** | **`-13.90`** | `-5.82 W` | **`+36.70 T`** (`+24.3 MHz`) | Full `K`-axis `WGMMA` ceiling (`== K_all_1 = -11.25 W / +36.07 T`) |
| `K_mod2 / mod4 / mod8` | `-8.26 / -6.63 / -7.48 W` | `-9.75..-8.88` | `-2.62 W` (`mod2`) | — | All inherit `k <-> k^16` (`-6.80 W`) + `s1` (`-1.45 W`) |
| **`K_s32_pair` / `K_s64_pair` / `K_s32_q`** | `-0.60 / -0.20 / -0.89 W` | `-0.67..-1.05` | `-0.16 W` (`s32_q`) | `+2.30 T` (`-4.4 MHz`) | **Cross-instruction `k -> k+32` `WGMMA` = `0 W`!** |
| **`K_s128_p` / `K_s256_st` / `K_all_32`** | `+0.67 / +0.94 / +0.86 W` | `+0.78..+1.09` | `+0.56 / -0.23 / -0.55 W` | `-0.83 / -3.31 / -1.99 T` | **Cross-panel (`k+128`) & cross-stage (`k+256`) `K`-axis = `0 W`!** |
| **`K_log_q4` (exact `wire::packed` 4-quad)** | **`-7.35 W`** | **`-8.64`** | `-2.42 W` | **`+22.15 T`** (`+30.7 MHz`) | Maps `{4q..4q+3} -> {p, p+1, p^16, (p+1)^16}` (captures `K_s16 + K_s1`!) |
| `N4+K_s16` / `N4+K_log_q4` / `N4+K_clq32` | `-85.42 / -85.82 / -88.33 W` | `-100.9..-104.4` | `-44.28 / -45.46 / -46.34 W` | `+267.04 T` (`N4+K_s16`) | Additive (`~-5.5..-8.0 W` on top of `-80.33 W` `N_clq4`); `N4+K_s32_q = -80.65 W` |

- **Exact Information-Theoretic Falsification of `K`-Axis Permutations**:
  - Scaling to `132`-SM `1a971c1` (`S_wgmma = 1.20×`, `S_tma = 3.06 / 12.62 = 0.242×`): full synthetic `K_log_q4` budget across all 4 hidden layers is `-7.35 * 1.20 + (-2.42 * 0.242) = -9.41 W`, or **`-2.35 W / layer`** (vs `-38.0 W / layer` for `N`-axis — `16.2×` weaker).
  - For random `4,096`-byte (`32,768`-bit) columns ($\sigma/\mu = 90.51/16384 = 0.552\%$), max realizable `4096!` Hamming cut is `~1.75%`:
    - **`P_0` repurposed to `W_1` `K`-axis**: ceiling **`-0.041 W` (`+0.13 TOPS` gross)** — smaller than `P_0` on `W_0` `N`-axis (`512`-bit rows have `8×` higher $\sigma/\mu = 4.42\%$ -> `~14%` Hamming cut $\approx -0.06$ W on `4` SMs).
    - **Joint $(N_\ell, K_{\ell+1})$ on `P_1..P_3`**: quadrature bound for independent $W_\ell \perp W_{\ell+1}$ is $\sqrt{38^2 + 2.35^2} - 38 = +0.19\%$ of `-2.31 W` = **`-0.0044 W` (`4.4 mW`, `+0.014 TOPS` ceiling)**, `10×` smaller than `W^T` `BMMA` compute cost. **Closed.**

### 23.3 Per-Bit `b0..b7` `N`-Axis `WGMMA` Silicon Power Law (`400 W` `h100-nvl-vm-1`, `Job 9752`, `64`-SM Locked `1,605.0 MHz`, `MT19937_64`)

| Pattern (`B`-operand `W`, `ham/B`, `pop/B = 4.006`) | `W` (`1,605.0 MHz`) | `dW` (ABA vs `RAND`) | `dmJ/T` | Silicon Meaning |
|---|---:|---:|---:|---|
| **`N4_100_b0 .. b6` (`ham = 3.50/B`, 1 bit `100%` matched)** | `308.26..304.91` | **`-5.57..-6.79 W`** (`-6.17 W` mean) | `-6.77..-7.92` | **`b0..b6` are uniform (`-6.53, -6.40, -5.57, -5.88, -5.98, -6.04, -6.79 W`)!** |
| **`N4_100_b7` (sign bit `100%` matched, `ham = 3.50/B`)** | `302.24` | **`-9.03 W`** (`1.46×` `b0..b6`!) | **`-10.60`** | **Sign bit (`b7`) is `1.46×` hotter on NVL (`1.52×` on SXM: `-14.40` vs `-9.48 W`)** |
| **`N4_all` (all 8 bits matched, `ham = 0.00/B`)** | `228.95` | **`-79.18 W`** | **`-94.21`** | `-26.96 W` superadditive over $\sum_{b=0}^7 \text{dW}_b = -52.22$ W (only reachable near $h \to 0\%$) |
| **`F40_b0..b7` (`ham = 3.801/B`, `40%` on 1 bit)** | `308.85..306.65` | **`-1.73..-2.50 W`** (`-2.07 W` mean) | `-2.08..-3.12` | Flat in realistic partial-correlation regime (`F40_b7 = -2.38 W`) |
| **`F40_unif` vs `F40_b0b7` (`ham = 3.801/B`, same `0.40 b/B`)** | `306.80 / 306.43` | **`-1.93 W` vs `-2.24 W`** | `-2.35 / -2.61` | Only `-0.31 W` at `-5%` Hamming (`16%` diff) |
| *SXM static `0`/`1` polarity (`bitpos_probe2`, `1,843 MHz`)* | — | `b0/b3=0`: `-22.3/-20.2 W` vs `=1`: `-13.8/-11.8 W` | — | **`b0..b6`: `0` is `-8.5 W` cooler; `b7`: `1` is `-9.8 W` cooler** (`-21.5` vs `-11.8 W`, 2's-comp sign-magnitude) |

- **Bit-Weighted `BMMA` Falsification**: With `p_tot = [1, 1, 1, 1, 1, 1, 1, 1.35]` (`75%` `WGMMA` + `25%` uniform `TMA`), the Cauchy-Schwarz ceiling over unweighted `1:1:1:1:1:1:1:1` `BMMA` is $\sqrt{8 \sum p_b^2}/\sum p_b = 1.0065\times$ (`+0.65%` of `-2.31 W` = **`-0.015 W` = `+0.03 TOPS`**), smaller than the extra `BMMA` pass cost. Unweighted `BMMA` is `99.3%` bit-optimal. **Closed.**

### 23.4 `Dual-ParC4 + Par32-D4` Deep `N`-Axis Local-Optimum Closure (SXM Labs: `mm_diag`, `par32_deg6_lab`, `parc4_deep_lab`)
- Baseline `1a971c1` (`TPOW_PARC4=2`, `q8=(v-15744)>>2`, `K=12, R=11, R_POT=3, alpha=1.0, SYM_CUT=true`): `H01=16096.4, H12=16098.6, H23=16102.3, H30=16140.5, R1=16237.3, ID=16344.3` -> **`Model_dW = -2.313 W` in `1.30 ms`** (`93.0%` of `C_4` first-moment bound, `92.1%` of fixed-quad `D4` bound).
- **All 8 combinatorial refinements proved flat or worse (Do NOT Re-Test)**:
  - `q8` shift=1 (`(v-boff)>>1`, `boff ∈ {15900,15960,16000,16040}`): `-2.308..-2.314 W` (flat).
  - Degree-6 vertex `2-opt` (`v2opt`, `cand_nbrs=2,4,6`, up to `50` iters): only `12` improving swaps across `16,384` vertices (`-2.314 W`).
  - Quad-`D4` `2-opt` (`q2opt`, `2.1M` pairs): only `21` swaps (`-2.314 W`, `+11.5 ms`).
  - Half-quad edge-pair recombination (`e2opt`, `2.1M` pairs): only `25` swaps (`-2.315 W`, `+12.5 ms`).
  - Reflection-preserving `D4` ring `2-opt` (`ring2opt`): `0.000 W` (`-2.312 W`).
  - Direct free-vertex joint degree-6 ring packing (`Par32-Deg6`, `N_B=256..1024, pot=0..72`): `-2.099..-2.237 W` (`16–105 ms`, worse).
  - `Dual-ParC4` LP dual `R_POT ∈ {2,3,4}` × `alpha ∈ [1.0..3.0]` × `SYM_CUT`: `R_POT=3, alpha=1.0, SYM=true` is exact peak (`FULL` = `-2.319 W`, `-0.006 W` for `+0.25 ms` = net negative; `K16_R15` = `-2.318 W`).
  - Channel sign flips (`±1` / `~`): blocked by `int8` `-128` asymmetry (`-(-128) = +128 ∉ int8`).

### 23.5 `make_model` `nsys` Anatomy, Coalesced `BMMA128`, Hopper DSMEM `Cluster<16>` `Par32-D4`, & `W_0`-Perm NVL ABBA (`Jobs 9737, 9740, 9892, 9934`)
- **Kernel-level SXM speedups (`diff = 0` bit-for-bit identical, `STACK:0 LOCAL:0`, `C751=0`, `43/43 + 20B + portable + tpow-kat` PASS)**:
  - **Coalesced `uint4` SMEM epilogue in `bmma_dist_128x128_and_4096`** (`sOut[128][128] + sOutT[128][144]` reusing dead `sA`): **`607.4 -> 503.3 us` (`-104.1 us`, `126 -> 122` regs, `32×` fewer store txns)**.
  - **Hopper DSMEM `d4_par32_cluster_kernel<4096, 16>`** (replaces `61` launches `30×(eval+arbiter)+close` with `1` stateless cluster kernel, `48` regs, `42.5 KiB` SMEM, portable `Cluster<8>` fallback): **`531.7 -> 467.7 us` (`-64.0 us` standalone; `62 -> 2` launches)**.
  - **U8S8 rowsum-folded `prg_fill_w0_b0_kernel`** (`32` CTAs, `__dp4a` + `__shfl_xor_sync(..., 1)` + `512 B` SMEM, `~4 us`) drops `w0_perm_graph`, cutting standalone `make_model` from `~2.45 ms -> 1.92 ms` SXM (`w2_now0_serial_c16`: `pipe_start = 3.98 ms` vs `1a971c1` `4.14 ms`).
- **Real `400 W` `h100-nvl-vm-1` `2^22` Soaked (`67–70 C`) ABBA Directly vs `1a971c1` (`ctrl_1a971c1_{pure,vnni}`)**:
  - `w1_now0_e40_c16` (`now0 + coal + cl16 + early embed 40p`, `2p` Pure, Job `9892`): **`-1.220 T (0/2: -1.184, -1.255), ddt +6.74 ms, dPej +0.71 W, dEff -0.00066`** — overlapped `embed(0)` + `BMMA` + `Cluster<16>` thrashes under `400 W` cap.
  - `w3_fastw0q_post52_c0` (`W_0` quads-only + `coal` + `S.side_mid post52`, `2p` Pure, Job `9892`): **`+0.085 T (1/2), ddt -0.47 ms, dPss +0.01 W`** — flat.
  - `w2_now0_serial_c16` (`now0_fold + coal_bmma + Cluster<16> Par32-D4`, `1.92 ms` `make_model`, `2p` Pure screen Job `9892` `+0.442 T (2/2), ddt -2.45 ms, dPss -0.07 W, dPej -0.53 W`) -> **4-Pair Dual-Mode Confirmatory (`Job 9934`)**:
    - **Full-VNNI (`4p, 69 C`)**: **`med_dTOPS = +0.025 / mean +0.096 T (2/4: +0.521, -0.186, +0.189, -0.139)`, `ddt = -0.53 ms`, `dSMm = +0.13 MHz`, `dPss = +0.13 W (2/4)`, `dPej = -1.22 W (4/4)`, `CPUmax = 1.9694`** -> **FLAT (`+0.002%`, fails `dPss <= 0`)**.
    - **GPU-Pure (`4p, 69–70 C`)**: **`med_dTOPS = -0.101 / mean +0.206 T (1/4: -0.249, -0.183, +1.273, -0.018)`, `ddt = -1.14 ms`, `dSMm = -1.53 MHz`, `dPss = +0.02 W`, `dPej = +0.46 W`** -> **FLAT / FAILS `#491`**.
- **Verdict (`1a971c1` Solver Code Held Untouched Under `#491` & `AGENTS.md` Rule #6)**: Both `K`-axis permutations, per-bit `b0..b7` bit-weighted `BMMA`, `Dual-ParC4` degree-6 `2-opt`/`Deg6` refinements, and `W_0`-perm elimination are decisively closed on real `400 W` `H100 NVL`. Note: `coal_bmma` (`-104 us` SXM) and `Cluster<16> Par32-D4` (`-64 us` SXM) with `W_0` perm retained are exact `diff=0` `make_model` primitives (`~-230 us` NVL = `+0.04 TOPS` ceiling on `B0_FRONT=1`), held out of solver edits under Rule #6.

---

## 24. Split-N128 Boundary Epilogue-WGMMA Overlap (`m64n128k32` on `t = 15` / `t = 0`) & Zero-`m64n128` Split-RS-WGMMA (`quant || RS-WGMMA`) Silicon Closure (`neon-split128-overlap`, 2026-12-21, atop `5d45b8b` & `c2bb501`, `0` solver edits)

### 24.1 Exact `ptxas 13.4` (`sm_90a`) Compiler Laws for Mixed `m64n256k32` + `m64n128k32` (All `43/43` + `20`-Bundle `2.03M` + CPU `tpow-kat` Bit-Exact)
1. **Exact `SW_B` Right-Half Descriptor Offset**: Under `wire::panel_byte<W>(r, k)`, shifting `r -> r + 128` adds `128 * W` bytes without changing swizzle phase -> **`kHalfBDesc = 8u * TPOW_W_SWIZZLE`** in 16-byte descriptor units (`256u = 4,096 B` for `SW_B = 32`, `512u` for `SW_B = 64`, `1024u` for `SW_B = 128`). Proven bit-exact across `26+` binaries (`43/43` + `20`-bundle `2,027,520` units + CPU `tpow-kat`, `sha = 02c4adc947d30f62`).
2. **Mandatory `C751=0` & `STACK:0` Rules on `ptxas 13.4` (`sm_90a`)**:
   - **Accumulator SROA**: `uint32_t c[128]` with `c + 64` breaks `cicc` SROA (`STACK:512`). Must split into `uint32_t c0[64], c1[64]` (`mma_split` for `m64n256k32`, `mma_n128` for `m64n128k32`).
   - **Catastrophic Global `C7511` Serialization**: A *single* `C7511` warning anywhere in a kernel (e.g., `Batch B` CSE'ing `8 × 64-bit` `A`-descriptors from `Batch A`, or `L4` refilling `>32` regs behind `RS-WGMMA`) causes `ptxas 13.4` to emit `WARPGROUP.DEPBAR.LE gsb0, 0x0` after **every single `IGMMA`** in that entire kernel (`DEPBAR: 14 -> 80`), losing **`-90..-200 TOPS`** (`dEff -0.075..-0.175`, even if only `16`-CTA `Mid42` hits `C7511`!).
   - **Uniform-Preserving Anti-LICM / Anti-CSE**: `asm volatile("" : "+r"(ax), "+r"(bw))` prevents `cicc` LICM/CSE but breaks `UR` uniformity (`R2UR`), triggering `C7511`. Adding a CTA-uniform `iter`-sentinel (`const uint32_t z = (iter == 0xffffffffu - Tag) ? 1u : 0u; a += z; b += z;`) compiles to 1 `USELP`, keeps `gdesc[URxx]` 100% uniform, breaks `Batch A -> Batch B` `16`-reg `A`-descriptor CSE, and drops register count by `6–16` GPRs (`C751=0`, `STACK:0`).
   - **`L4` `+48`-Reg Dead-Slice & Zero-Drain Schedule**: Leaving `c0[16..63]` unrefilled across `quant(4..7)` and `RS-WGMMA` (writing `kc=4..7` directly into `c0[16..31]` while `c1[0..63]` is dead, refilling only `32` regs `c1[32..63]` behind `RS-WGMMA`, then interleaving all `96` remaining refills inside `16× REDG`) + `4-LDS` `quant_kc_fast` + `NOT14=1` (`WG2` skipping `t=14` drain so `barrier.arrive 4, 256` does not stall `WG1` at `TPOW_STAGGER_T=15`) + `FUSEP1=2` (back-to-back `panel 1` + `panel 0 LEFT` + `panel 0 RIGHT` -> `DEPBAR.LE 0x3` [`release(0)`] -> `DEPBAR.LE 0x2` [`W5 TMA`] -> `DEPBAR.LE 0x1` [`quant kc=0..3`] -> `DEPBAR.LE 0x0`) achieves textbook **`C751=0, STACK:0, REG:161, DEPBAR=15`** SASS (`g1_cc8_l4`).

### 24.2 Measured `700 W` `h100-sxm-1` & `400 W` `h100-nvl-vm-1` Silicon Shootout (`ALL C751=0, STACK:0`, `43/43 + 20B` Bit-Exact, Jobs `10311, 10315, 10372, 10377, 10396, 10422, 10423, 10452`)

| Candidate (`C751=0, STACK:0`, `2p` `2^22` ABBA vs `ctrl_cc8` / `ctrl_5d45`) | Key SASS / Extra `A` Reads | `700 W` SXM `med_dTOPS` / `dEff` / `dSMm` | `400 W` NVL Pure (`69–70 C`) `dTOPS` / `dEff` / `dSMm` / `dPej` | `400 W` NVL VNNI (`69 C`) `dTOPS` / `dEff` / `dSMm` / `dPej` | Verdict |
|---|---|---:|---:|---:|---|
| **`g1_cc8_l4`** (`L4` `t=15 p0` Split-N128, `NOT14=1, FUSEP1=2, 4-LDS, REDGFULL=1`) vs `cc8` | `R161/S0, DEPBAR=15, +3.125% A` | **`-1.758` (`0/2`)** / `-0.00067` / `-0.57` | **`-1.863` (`0/2`)** / `-0.00154` / `+0.34` / `-0.70 W` | **`-2.169` (`0/2`)** / `-0.00099` / `-0.78` / `+0.24 W` | **CLOSED** |
| *`L4` progressive ablation vs `cc8` (`w6` -> `e6` -> `k2` -> `g1`)* | *removing `p1` drain -> `4-LDS` -> `t14` drain* | *`dEff`: `-0.00718 -> -0.00633 -> -0.00495 -> -0.00067`* | *`w6_l4` Pure: `-6.113 T / -0.00606` -> `g1`: `-1.863 T / -0.00154`* | *—* | *`NOT14=1` worth `+0.00428 eff`* |
| **`g3_cc8_l2`** (`L2` `t=15` Split-N128, `NOT14=1`, `l12_44/42`) vs `cc8` | `R162/S0, DEPBAR=13, +6.25% A` | **`-9.475` (`0/2`)** / `-0.00339` / `-3.50` | **`-4.540` (`0/2`)** / `-0.00226` / `-1.37` / `+0.15 W` | **`-4.445` (`0/2`)** / `-0.00245` / `-0.99` / `-0.17 W` | **CLOSED** |
| **`g5_cc8_l3`** (`L3` `t=15` Split-N128, `NOT14=1`, `l34_44/12`) vs `cc8` | `R160/S0, DEPBAR=15, +6.25% A` | **`-6.255` (`0/2`)** / `-0.00054` / `-5.05` | **`-3.835` (`0/2`)** / `-0.00469` / `+2.94` / `-0.55 W` | — | **CLOSED** |
| **`g6_5d_l3`** (`L3` `t=15` Split-N128, `NOT14=1`, `l34_44/12`) vs `5d45b8b` | `R160/S0, DEPBAR=15, +6.25% A` | **`-0.413` (`0/2`)** / `+0.00053` / `-1.26` | **`-0.425` (`0/2`)** / `+0.00109` / `-2.04` / `+0.36 W` | **`-0.319` (`1/2`)** / `+0.00061` / `-1.23` / `+1.08 W` | **CLOSED** (`+A` power > `+dEff`) |
| **`r1_cc8_rs2_p`** (**Zero-`m64n128`** `4+4` `quant \|\| RS-WGMMA`) vs `cc8` | `R163/S0, IGMMA=72, DEPBAR=14, 0% A` | **`-4.661` (`0/2`)** / `-0.00156` / `-1.89` | — | — | **CLOSED** (RF/fence stall) |
| **`r2_cc8_rs4_p`** (**Zero-`m64n128`** `2+2+2+2` `quant \|\| RS-WGMMA`) vs `cc8` | `R165/S0, IGMMA=72, DEPBAR=14, 0% A` | **`-9.017` (`0/2`)** / `-0.00487` / `-0.65` | — | — | **CLOSED** (monotonic loss) |
| **`r3_cc8_rs8_p`** (**Zero-`m64n128`** `1×8` streaming `quant \|\| RS-WGMMA`) vs `cc8` | `R166/S0, IGMMA=72, DEPBAR=14, 0% A` | **`-8.930` (`0/2`)** / `-0.00449` / `-1.19` | — | — | **CLOSED** (monotonic loss) |
| **`r4/r5/r6_5d_rs{2,4,8}_p`** (`4+4` / `2×4` / `1×8` `Split-RS`) vs `5d45b8b` | `R163..166/S0, IGMMA=72, 0% A` | **`-7.45 / -1.17 / -3.48`** (`-8.1/+3.5/+5.1 MHz`) | — | — | **CLOSED** |

### 24.3 Fundamental Hopper `sm_90a` Silicon Law Proved (Do NOT Re-Test Intra-Warpgroup Epilogue-WGMMA Overlap)
1. **3-WG Inter-Warpgroup Stagger Already Captures `~70%` of Epilogue Overlap Free**: As confirmed by `L2_Main44 = 49,967 cyc/til` (`98.37%` of `49,152` TC floor despite `1,981 cyc` per-WG epilogue) and `L4_Main44 = 50,486 cyc/til` (`98.12%` of `49,536` TC floor despite `2,887 cyc` per-WG epilogue), `WG0`/`WG1`/`WG2` stagger already hides most epilogue latency behind sibling warpgroups' Tensor Core execution with zero extra instructions or SMEM reads.
2. **Monotonic Intra-WG `ALU/LDS || WGMMA` Contention Penalty (`r1 -> r2 -> r3`)**: Even with **zero `m64n128k32`**, **zero extra `A` SMEM reads**, **identical `IGMMA=72`**, and **identical `DEPBAR=14`**, splitting `L4`'s `1×8 RS-WGMMA` into `2×4` (`-0.00156 eff`), `4×2` (`-0.00487 eff`), or `8×1` (`-0.00449 eff`) to overlap `quant_kc` (`IMAD+PRMT+LDS.64`) concurrently with `RS-WGMMA` monotonically degrades efficiency because (a) epilogue `IMAD`/`PRMT`/`LDS` fights `IGMMA` for the exact same `64 KiB`/subpartition Register File banks (`R24..R151`), and (b) extra `wgmma.fence.sync.aligned` + `wgmma.commit_group` barriers split `8`-deep accumulator forwarding.
3. **Why Split-N128 Boundary Overlap Cannot Beat `m64n256k32` on Hopper**: Adding `+3.125%` (`L4 panel 0`) or `+6.25%` (`L2`/`L3` `t=15`) duplicate `A`-operand SMEM reads + `2×` `IGMMA` issue energy compounds the intra-WG RF contention with a `-0.8..-5.1 MHz` dynamic power clock drag (`+0.36..+2.52 W`). Even on slack `L3` (`g6_5d_l3`, where earlier `prod_done` raised `dEff +0.00061..+0.00109`), the extra `A`-read power pulled SM clocks `-1.23..-2.04 MHz`, netting `-0.32..-0.43 TOPS`. Extending Split-N128 to `t = 0` (`m1`/`m3`) doubles the `A`-read/power penalty (`+6.25%..+12.5%`) and overflows the `168`-register budget (`C7511` + `STACK:8..160`). **`5d45b8b` solver code held untouched.**
