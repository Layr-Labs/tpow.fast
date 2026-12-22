# Probe C: what data movement costs the current solver, in TOPS at 400 W

Date 2026-12-22. Node `h100-nvl-vm-1` (H100 NVL, 400 W, driver 595.91.07), soaked 66-70 C.
**Every ablated run is non-exact** (wrong digests by design). `ctl` is the unmodified arithmetic plus timers.
Numbers are [measured] from NVL jobs 12849 and 12851 unless marked [estimate] or [code].

## Answer

1. Movement, output stores and epilogue arithmetic together cost **136 TOPS** on current code: 1,288 with everything, 1,425 with everything removed. On commit `586c414` the same ladder gave 229.
2. **Yes, two terms are still above 40 TOPS**: weight delivery (49-57) and activation delivery (47).
   Each one is the sum of an L2 read and a shared-memory landing. My split puts all four parts at about 17-34 TOPS, so no single part reaches 40 [estimate].
3. **I found no design change that removes either term.** The bytes are set by tile size (registers) and cluster size (16 CTAs maximum). What is left to trim on known levers adds up to about 15 TOPS [estimate].
4. Even with all of it free, this solver would run at about 1,425 on a soaked die. That is below 1500.

## Ladder (cumulative removal)

132 SMs, 2^22 units per run, about 6.4-7.1 s per window, 4 runs per rung, 16 controls. Deltas are against the neighbouring controls, interpolated in run order.

| Rung | TOPS | Gain over control (sd) | Step | Step, L1+L2 phase | Step, L3+L4 phase | Interior W | NVML MHz | True SM clock, L12 / L34 MHz | Cycles per tile, L12 / L34 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Control | 1,288.3 | 0 | | | | 394.3 | 1,323 | 1,229 / 1,225 | 49,692 / 50,485 |
| 1. No output stores, no head reductions | 1,304.3 | +15.6 (1.3) | **+15.6** | +19.9 | +10.6 | 394.1 | 1,348 | 1,248 / 1,239 | 49,756 / 50,508 |
| 2. No epilogue arithmetic (a) | 1,313.3 | +24.7 (0.5) | **+9.1** | +13.1 | +4.9 | 394.0 | 1,355 | 1,255 / 1,243 | 49,514 / 50,511 |
| 3a. L3 input read from L2, not HBM | 1,320.7 | +32.2 (0.6) | **+7.5** | +0.7 | +14.4 | 394.2 | 1,362 | 1,256 / 1,257 | 49,527 / 50,524 |
| 3b. No activation loads | 1,367.8 | +79.4 (1.4) | **+47.2** | +46.5 | +46.0 | 393.8 | 1,414 | 1,300 / 1,299 | 49,454 / 50,489 |
| 4. No weight loads (bare loop) | 1,424.9 | +136.2 (1.9) | **+56.8** | +52.9 | +62.8 | 393.1 | 1,492 | 1,364 / 1,365 | 49,968 / 50,724 |

(a) L1-L3 fully removed. L4 keeps its byte packing, because removing it made the compiler spill. So this step is slightly low.

Phase columns are deltas of phase TOPS, taken from GPU timestamps around each graph (first and last bundle dropped). The true clock is `clock64` over `globaltimer` on seven SMs.

Power is pinned at 393-394 W on every rung and cycles per tile move by at most 0.6%. The loss is clock given up to power, not stalls.

## One thing removed at a time, from the full solver

| Variant | TOPS | Delta (sd) | L1+L2 phase | L3+L4 phase |
|---|---:|---:|---:|---:|
| No weight loads | 1,338.0 | **+49.3** (1.4) | +46.0 | +51.4 |
| No activation loads (also drops L3's HBM read) | 1,339.7 | **+51.1** (0.8) | +42.9 | +58.6 |
| Neither | 1,389.6 | +101.6 (0.8) | +87.0 | +114.2 |
| Y2 to X3 round trip kept in L2 (no HBM write or read) | 1,297.3 | +9.5 (0.4) | +9.2 | +10.7 |
| Weights read twice from L2, same landing | 1,270.1 | -17.6 (0.2) | -15.7 | -19.4 |

The two loads add up (49.3 + 51.1 against 101.6), so interaction is small.

## TOPS lost to each kind of movement: now against `586c414`

| Term | Now | Old (PP 13.1) | Bytes now, per tile per CTA [code] |
|---|---:|---:|---|
| Weight delivery, L2 to shared memory | 56.8 | 115.9 | 277 KiB L2 read, 898 KiB landed (was 448 and 896) |
| Activation delivery, L2 to shared memory | 47.2 | 31.0 | 218 KiB L2 read, 767 KiB landed (was 96 and 768) |
| Activation HBM read | 7.5 | 34.4 | 12 KiB (48 on L3 tiles only) |
| Epilogue arithmetic | 9.1 | 15.8 | none |
| Output store, L2 and HBM | 15.6 | 32.5 | 42 KiB (48 for L1-L3, 24 for L4 reductions) |
| **Total** | **136.2** | **229.5** | |

- Bytes are averages over all CTAs and both phases. A Main 4x4 CTA alone reads 224 KiB of weights and 192 KiB of activations from L2.
- The 4x4 cluster halved weight reads and doubled activation reads. The TOPS moved the same way.
- HBM traffic fell because only L3 now reads its input from HBM, and only L2 writes there.
- The old ladder ran at 55-60 C and this one at 66-70 C, and the code differs. Compare shares, not single TOPS.

## Energy per byte against the old law (L2 read = 3.33x shared-memory write)

At HEAD, weights and activations have nearly the same L2-to-landing ratio, so the ladder alone cannot separate the two. The double-read variant does it: +207 KiB of L2 reads per tile, no extra landing.

- Direct result: about 8.5 TOPS per 100 KiB of L2 read per tile. This includes a small stall (cycles +0.2% / +0.5%).
- Least-squares fit over five measured deltas: L2 to landing ratio **2.7**, or 2.1 if half of the cycle changes are charged as lost TOPS [estimate]. Residuals reach about 20% of the double-read effect.
- I read this as "2 to 3, consistent in direction with 3.33", not a precise value.

| Part [estimate from the fit] | Weights | Activations |
|---|---:|---:|
| L2 read and crossbar | 22-24 TOPS | 17-19 TOPS |
| Landing in shared memory | 29-34 TOPS | 25-29 TOPS |

The old law, applied to the new byte counts, predicts about 88 TOPS for weights and 42 for activations [estimate]; I measured 57 and 47. It overstates weight savings, as the previous synthesis suspected.

## What could still be removed

| Lever | Ceiling | Basis |
|---|---:|---|
| Y2 to X3 round trip off HBM | +9.5 | [measured] |
| Side CTAs read weights with no multicast (896-1,024 KiB against 224) | about +4 | [estimate], 53 KiB per tile on average |
| Side and Mid CTAs read activations at 2x the Main rate | about +2 | [estimate] |

These are ceilings for perfect removal. The rest is structural [argument, not measured]:

- **Landing.** Bytes landed per MAC depend only on tile height and width. The tile already uses 128 accumulators in each of 384 threads, with 161-167 of 168 registers used in the L34 Main and Side kernels.
- **L2 reads.** They fall only with larger clusters, and 16 CTAs is the limit in use. 4x4 is the best shape for 16.
- **Holding weights across tiles.** Shared memory has room for 2 of 16 stages, and the solver already reuses those 2. Splitting K further means spilling 192 KiB of partial sums out and back per visit, to save 128 KiB of weights.

## How far to trust it

- **Instrumentation is free.** `final_pure`, the shipped GPU-only binary, reads 1,287.4; `ctl` differs by 0.25 (sd 0.8).
- **Same structure in every variant.** Pipe kernels have equal static wgmma counts, zero spills and no serialisation warnings. TMA counts are equal except in the double-read variant.
- **Same allocations.** The offsets between weight slab, activation pages and partials are identical in all runs. Physical placement cannot be read.
- **Accumulator drift.** Repeating the same operands could change toggling. A variant that varies the pairing gave 1,422.2 against 1,424.9, so the effect is small.
- **Bare rung against a pure loop.** Probe A measured 1,451-1,457 for a pure wgmma loop at 68-70 C (job 12811). My bare rung is about 30 lower. It still contains L0, the head, the cluster handshake, layer sync and tiny transfers.
- **Heat.** The bare rung ran about 1 C hotter than its controls, which understates it by about 2 TOPS [estimate from probe A's slope].

**Removed loads still issue a 128-byte transfer.** My first version dropped the transfers completely. One variant deadlocked, and the bare loop lost 13% to stalls, because the weight multicast also keeps cluster rows in step. The old probe's row A1 shows a similar 15% stall. The 128-byte version keeps the timing and moves under 1% of the bytes.

## SXM cross-check (job 12884, 700 W, 3 runs per rung)

| | Stores | Epilogue | HBM read | Activations | Weights | Total |
|---|---:|---:|---:|---:|---:|---:|
| Step, TOPS | +24.5 | +11.9 | +4.4 | +54.3 | +51.7 | +146.9 |

Control 1,682, bare 1,830. Same ranking of the two large terms against the rest; scatter is up to about 7 TOPS.

## Not done

- No fixed-clock energy measurement, so energy per byte comes from TOPS at the cap.
- L2-read and landing energy are not isolated by a direct landing-only variant. A four-times-read variant stalled 13% on SXM (L2 bandwidth) and was not run on the NVL.
- HBM bytes were not read from counters. "No HBM" is inferred from the 3 MiB window.
- Nothing was measured on the ranked host.

## Files

- Remote: `<cluster>/tpow-swarm/probe_movement/` (`src/`, `patch_abl.py`, `build.sh`, `runlad.py`, `nvl.sh`, `bin/`, `logs/nvl_12849.*`, `logs/nvl_12851.*`, `logs/sxm_12884.*`)
- Local: `<local-scratch>/swarm2/movement/` (`analyze.py` and `bytes.py` reproduce the tables)
- The old probe is `carbon_30w_forensics/forensics_30w_probe.cu`, a standalone single-layer kernel. I did not reuse it: the ladder here patches the real pipeline and is selected by `TPOW_ABL`.
- NVL time used: 655 s (10.9 of 25 minutes).
