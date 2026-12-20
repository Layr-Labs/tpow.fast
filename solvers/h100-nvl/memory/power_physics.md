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
