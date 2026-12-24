# relay_stores: energy spent after the multiply

**Result: no candidate. Three distinct ideas measured neutral or negative, so I stopped. No patch.**

- Base: clean tree, `tpow_solver.cu` md5 4ce561d2a5f764f4fd6fc480cc534ede.
- Remote: `<cluster>/tpow-swarm/relay_stores/` (binaries in `bin/`, logs in `logs/`, micro-benchmarks in `home/`).
- Local sources: `<local-scratch>/swarm3/stores/`.
- NVL runs are Pure builds at about 394 W, 68 C, 2^22 units per run. Deltas are against interpolated neighbouring controls in the same job.
- Not done, because nothing qualified: digest comparison, `verify_exact_ext.py`, formal ABBA, VNNI build, CPU-core measurement.

## 1. What the lever is worth (non-exact ablations, job 13045, n=3, 13 controls, mean 1289.31, sd 1.09)

| Removed or made free | dTOPS (sd) |
|---|---|
| L1 stores (Y1, L2 ring) | +2.53 (0.84) |
| L2 stores (Y2, to HBM) | **+8.59 (0.50)** |
| L3 stores (Y3, L2 ring) | -1.24 (1.26) |
| Head reductions | +1.55 (0.72) |
| Y1 ring shrunk to 384 KiB (ceiling for fixing its write-back) | +1.82 (0.20) |
| X1 read from 384 KiB | +0.36 (1.14) |
| Y3 ring shrunk to 384 KiB | -0.39 (1.69) |
| Y2 writes kept in 3 MiB of L2 | +5.51 (2.01) |

The four store and reduction rows sum to about +11.4, not 15.6. Most of it is Y2 going to HBM.
[inference] That write cannot be dropped: four 16 MiB weight sets exceed the 60 MiB L2, so activations must leave L2 once between the two phases, and uniform bytes do not compress.
From the SASS, stores are already full-line (each warp store covers four 128 B lines) and the epilogue costs about 7 instructions per 4 outputs. I found no cheaper exact form [reasoning, not measured].

## 2. Idea 1: cache policy of the L2 rings (job 13093, 4:49, n=3, 13 controls, mean 1288.89, sd 0.82)

Hypothesis: keeping Y1 out of the evict_first way recovers part of the +1.8 write-back ceiling. Hints only, so exact by construction; digests were not compared.

| Variant | dTOPS (sd) |
|---|---|
| p1: Y1 stores evict_normal | -1.95 (1.33) |
| p2: Y1 reads evict_normal | -0.26 (1.28) |
| p3: both | -5.84 (1.61) |
| p4: Y1 reads evict_unchanged | -1.34 (0.70) |
| p5: p1 + p4 | -3.31 (2.46) |
| y3en: Y3 stores evict_normal | +0.05 (0.44) |

Verdict: neutral or negative.

## 3. Idea 2: fewer, wider head reductions (same job)

Hypothesis: 8 `red.u64` instead of 16 `red.u32` halves the packets, ceiling +1.55.
r64 (non-exact sizing, carries between halves ignored): **-1.14 (0.22)**. Verdict: negative before paying for exact carries.

## 4. Idea 3: place activations in the L2 half that uses them

### Facts measured
- Each 4 KiB chunk belongs to one L2 half, chosen by a parity of address bits. Within a 2 MiB page: bits 12, 13, 16, 17, 19 on SXM and 12, 13, 15, 17, 19 on NVL, plus one bit per page. The SXM map predicted 20,000 of 20,000 sampled chunks in each of the four mapped binaries. On NVL the bits come from a 4 MiB probe in job 13166; the per-run check there was not captured.
- SXM board power at equal store traffic (2.02 TB/s, synthetic, 3 repeats, `home/pow.log`): near 281-287 W, mixed 316-317 W, far 338-341 W. Near to far is about 27 pJ/B at SXM clocks.
- TMA loads that hit L2 cost the same for near, mixed and far homes (189.4 / 189.3 / 188.9 W, 6 repeats, `home/pow2.log`). Weights therefore gain nothing from placement.
- The `ld.global` rows in `pow.log` missed their pacing, so they are not comparable. Do not use them.

### Sizing on NVL (job 13176, 3:11, n=4, 5 controls, mean 1288.18, sd 0.34)
Y2 is written, and X3 read, only by uGPU_B, but the lines are split 50/50 between halves. Near and far variants run identical code, so half of near minus far estimates the gain over today's mix. All non-exact.

| Variant | dTOPS (sd) | L12 | L34 |
|---|---|---|---|
| sn: Y2 stores near | +1.48 (1.44) | +2.39 | +0.90 |
| sf: Y2 stores far | +0.04 (0.83) | -1.85 | +0.91 |
| hn: Y2 stores and X3 reads near | -30.63 (1.13) | +21.94 | -81.06 |
| hf: Y2 stores and X3 reads far | -34.49 (0.71) | +16.00 | -84.61 |

- Ceiling: about **+0.7** for stores alone and **+1.9** for stores plus reads.
- Stores alone cannot be built: X3 must be read from wherever Y2 was written.
- A half is contiguous for at most 8 KiB, so every 12 KiB X3 load has to be split. As three 4 KiB loads this cost about 31 TOPS. Two pieces (8 + 4 KiB) were not tried; they would have to cost under 2 TOPS to break even.
- It would also need twice the slab, so K would drop from 81 to about 40.
- Confounder: hn and hf spill 184 bytes in the small L3 side kernel (`hidden_pipe_l34<1,2>`), so part of the 31 TOPS may be that spill or the address lookup. h0, sn and sf pass the gate.

Verdict: negative.

## 5. Dropped without a run
- `discard.L2` on consumed Y1: ceiling +1.8, and the repo notes record it as slower than HBM.
- Vector f32 reductions: sums can reach about 2^25, beyond exact f32 integers.
- Y2 `.cs` or evict_normal stores: already logged as neutral in the repo notes. I did not re-measure.

## 6. Leads for other levers
- L34 looks very sensitive to TMA piece size: 12 KiB split into 3 x 4 KiB cost about 6% of its rate, with the confounder above. Fewer, larger X loads may be worth a test by whoever owns loads.

## 7. NVL time
13045 6:23, 13093 4:49, 13166 0:02, 13176 3:11: **14.4 of 40 minutes**.
