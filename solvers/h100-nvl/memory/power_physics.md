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
