# relay_delivery: operand delivery (weights and activations into shared memory)

2026-12-22. Remote `W=<cluster>/tpow-swarm/relay_delivery`. Base: `base_anatomy/base_src` (md5 4ce561d2...).
Measured unless marked [estimate]. NVL = h100-nvl-vm-1, soaked 68-69 C, ABBA pairs against the base binary in the same job.

## Result

- **The +5 target was not met, and I found no way to reach it in this lever.**
- The best exact change is worth about **+1.0 TOPS**: +1.13 pure (4/4 pairs) and +0.93 VNNI (4/4 pairs). That is **below the +1.5 keep threshold**, so I report the outcome as neutral.
- It is a small patch with no allocation change, so it could be stacked on another gain. It is not worth a submission alone.
- Bytes per tile look close to their floor. The one free parameter that moved TOPS was the size of each transfer.

## What was tried

### 1. Keep more weights across tiles (non-exact sizing)
The solver already reuses 2 of 16 weight stages at each turn. I shrank further weight loads to 128 bytes, with the same number of transfers.

| Ablation | Bytes removed per Main CTA per tile | NVL dTOPS, 2 pairs |
|---|---|---:|
| 1 more stage (2 panels) | 64 KiB landed, 16 KiB L2 | +3.44 (3.51, 3.38) |
| 2 more stages (4 panels) | 128 KiB landed, 32 KiB L2 | +4.60 (4.01, 5.19) |

Shared memory has room for at most 1 to 1.5 more panels, and only if X were delivered per warpgroup in small pieces. That is worth +1.2 to +2.6 [estimate] before added overhead. Under 4, so not built.

### 2. Side CTAs' unshared weights (non-exact sizing)
12 of 132 CTAs (1x2 pairs) read weights with no multicast. Removing all their weight loads after the first tile: **+5.73** (5.92, 5.53). That is a ceiling including landing.
- Exact alternative, 2x1 pairs: 1,216 against 1,280 KiB of L2 reads per side tile, about +0.3 TOPS [estimate]. Not built.
- **Discard the first version of this test** (`abl_sw`, +24.6 and +10.1 on SXM). It also skipped the first tile's load, so those CTAs may have multiplied by blank memory.

### 3. Clusters larger than 16 CTAs
A 3x6 cluster would absorb the side pairs. The driver refuses sizes 17 and 18 (`cudaErrorInvalidClusterSize`; SXM, `ub/cs.cu`). Closed.

### 4. Activation reads crossing between the two L2 halves
Question: do the four clusters reading a strip each cross the die? Pointer chase on SXM (`ub/near.cu`): first remote read 377 cycles, second 290, local 290. The line is cached near the reader after one crossing, so there is nothing to remove. Tested with ordinary loads, not TMA.

### 5. Transfer size and who issues (exact)

| Variant | Change | NVL dTOPS | Pairs |
|---|---|---:|---:|
| `split_12` | every W copy in 2 x 16 KiB | +1.26 | 5 (5 positive) |
| `split_22` | W and X copies both in 2 | -1.27 | 3 (0 positive) |
| `xa1_w2` | one 24 KiB X copy per panel, issuers alternate by slot, W in 2 | **-5.24** | 2 |
| `wq1_w1` | all 4 CTAs of a column issue 16 KiB of W each stage | -0.14 | 2 |
| `wq1_w2` | same, each in 2 x 8 KiB | -0.40 | 2 |
| `sm_210` | split side W only, in 2 | -0.07 | 2 |
| `sm_120` | split main and mid W only, in 2 | +0.84 | 2 |
| `sm_240` | side in 2, main in 4 | -0.58 | 2 |
| `sm_420` | side in 4, main in 2 | +1.83, then **+1.26** on 6 fresh pairs | 2 + 6 |

SXM only: `xa1_w1` (X alternating, W whole) -9.1 over 2 pairs; W issued before X, -5.4 and -3.2, one pair each. SXM scatter is several TOPS, so these are weak.

Notes:
- `sm_420` was chosen as the best of about ten variants, so its first +1.83 is biased. Use the fresh +1.26. It is not distinguishable from `split_12`.
- The gain comes without a consistent clock change, so it looks like fewer stall cycles, not less energy [inference; I did not run the cycle trace].
- `xa1_w2` lost 5 TOPS while the clock rose 2 MHz. Piling 56 KiB on one issuer hurts [inference: load latency].

## Final candidate

Patch: `<local-scratch>/swarm3/relay_delivery.patch` (one file, `tpow_solver.cu`; applies cleanly to the base).
In `issue_step` (L1/L2), `issue_l3` and `issue_l4`, each 32 KiB weight copy becomes 2 x 16 KiB (4x4 and 4x2 multicasts) or 4 x 8 KiB (1x2 pairs; 2 in the non-front L12 kernel, where 4 spilled). Same bytes, issuers, barriers and allocations. Macros `TPOW_W_SPLIT_MAIN=2`, `TPOW_W_SPLIT_SIDE=4`; setting both to 1 restores the old transfer sizes.

| Check | Result |
|---|---|
| Compile, CUDA 13.4.92 | `final_pure`, `final_vnni`: 0 spills, 0 stack, 0 C75x, max 166 registers. `final_bwrap`: builds, 0 C75x (its log has no spill data) |
| Host test | OK |
| Exactness, SXM job 13265 | pure, vnni, bwrap: 12/12 `verify_exact_ext`; full 2^22 with 0 mismatching units, 58/58 tpow-kat slices, 2 runs each |
| CPU cores, max | vnni 1.967, same as base; pure 0.009 |

| NVL ABBA of the final binaries | Pair deltas | Mean | Clock | Power |
|---|---|---:|---:|---:|
| pure, job 13268 | +1.24 +1.12 +1.73 +0.45 | **+1.13** | -1.9 MHz | -0.1 W |
| vnni, job 13269 | +1.51 +1.17 +0.77 +0.27 | **+0.93** | +0.4 MHz | -0.1 W |

Mean of the 8 pairs: +1.03. The final source compiles to slightly different machine code from `sm_420`, so it was re-verified and re-timed; the `sm_420` pairs are not counted here. `final_bwrap` was not timed on NVL.

## Not done
- No cycle trace of the final build, so the mechanism is unproven.
- No padding variants, because no allocation changes.
- The retention design was sized, never built.

## Jobs
NVL, 31.9 of 40 minutes: 13072 (ablations), 13095 (splits), 13172 (issuer variants), 13203 (side/main), 13220 (`sm_420` confirmation), 13268, 13269 (final).
Logs: `W/logs/nvl_<job>.log`, `W/logs/exact_final.log`; copies in `swarm3/relay_delivery_logs/`. SXM comparison runs were printed to the terminal only, not logged.
Sources: `W/src/{base,abl,split,xa,wq,sm,final}`. Patch scripts: `swarm3/relay_delivery_work/{abl,split,xalt,wquad,sidemain,clean}.py`.
