# relay_l12duty: idle tensor-core cycles in the L1||L2 phase

Local work dir: <local-scratch>/swarm4/l12duty (called L below)
Remote dir: <cluster>/tpow-swarm/relay_l12duty (called W below)
Base: public submission 36f3bc11, tpow_solver.cu md5 4ce561d2a5f764f4fd6fc480cc534ede

## Result

Candidate `w11` (source tree v/w1): exact, +1.32 TOPS on the NVL (15 pairs, 14 positive, sd 0.66, standard error 0.17).
It is above the +1 floor and below the +3 target. Nothing I tried reached +3.

What it does: at the L1||L2 tile boundary, two slow global atomics move off the warps everything else waits for.
1. TPOW_L12_CRED_W1: warp 1 of WG0 returns the consumed-input credits (t=6/14). The leader warp, which releases slots and
   issues every transfer, no longer does. The leader keeps the wait that guards its own transfer.
2. TPOW_L12_PUB_W1: warp 1 of WG0 (the last warpgroup to arrive) publishes Y1. WG2, first into the next tile, no longer does.
No allocation size or order change. Both macros default to 1; setting both to 0 restores the old paths (not rebuilt in that form).

## Gates (w11)

- gate.py PASS, pure and vnni: 0 spill bytes, 0 stack, 0 C75x, max 166 registers.
- SXM exactness, job 13557, log L/logs/ex_w11.txt: verify_exact_ext 12/12 for both builds; full 2^22 against base_pure, 0
  mismatching units, 2 repetitions each, EXACT22 PASS.
- CPU, vnni: 1.9672 cores max (base 1.9674), limit 1.98.
- Not done: a sandboxed (bwrap) build, and a run of the full ranked benchmark.

## NVL ABBA (soaked, interleaved, logs W/logs/abba_<job>.log)

| Job | Build | Pairs, TOPS delta | Mean | SM clock | Power |
|---|---|---|---|---|---|
| 13564 | pure | +0.244 +1.373 +1.828 +1.812 | +1.314 | -0.35 MHz | 0.00 W |
| 13587 | vnni | +1.446 -0.508 +1.077 +1.956 | +0.993 | -2.08 MHz | -0.09 W |
| 13611 | pure | +1.132 +1.323 +1.957 +1.437 +1.538 +1.643 +1.491 | +1.503 | -1.03 MHz | +0.11 W |

All 15: mean +1.317, median +1.446, clock -1.13 MHz, power +0.03 W. Pure only (11): +1.434. The vnni build alone (4 pairs)
is at +0.99, i.e. not shown to be above +1 by itself. No pair was left out. The third job was decided on after seeing 13564
and the first three pairs of 13587, before the fourth.
GPU time: 3:37 + 3:48 + 5:11 = 12.6 of 30 minutes.

## Where the time goes (SXM; job in brackets)

Replaying the submission times through an ideal server (1,024 cycles per batch) reproduces the measured loss and names the
late submission.
- Base: L1 idles mostly at WG2 t0 (about 325) and WG1 t2 (123-166); L2 at WG2 t15 (172-291) and WG2 t0 (142-190); Mid at
  WG2 t0 (about 370). [13382]
- Causes removed by w11: the leader spent about 1,250 cycles on credits at t14, delaying the slot-0 release; WG2 warp 8 was
  held by the publish barrier and its release.
- After w11 (light trace): loss 392 / 388 / 391 cycles per tile for L1 / L2 / Mid; largest are L1 WG1 t0 (363),
  Mid WG2 t0 (190), L2 WG2 t15 (154). [13565]
- The epilogue chain (t15 done to t0 submitted) takes about 2,000 cycles per warpgroup against about 535 statically
  scheduled. Without the bias loads (non-exact) it takes 1,436-1,676, so those loads cost roughly 400-550 cycles. [13485]
- Even so, that ablation lowered the traced period only from about 49,590 to 49,543 [13465]. In [13485] it was 49,848 to
  49,301, but that control carried extra clock probes and is not a fair reference.
- Ordering effect like the L4 head hold: tested as w2 below, and it loses here.

## Variants, L12 cycles per tile (SXM, untraced `_s0` builds, repeatability about +/-10)

L34 stayed at 50,225-50,246 throughout. Every exact build below gave the base digest (prefix 050c76361eda626a).

| Variant | Hypothesis | Cycles | Job | Verdict |
|---|---|---|---|---|
| base | | 49,628-49,641 | 13382 13500 13565 | |
| **w11** | both atomics off the critical warps | 49,522-49,538 | 13382 13500 13565 | **kept, about -105** |
| w10 | credits only | 49,550 | 13382 | part of w11 |
| w01 | publish only | 49,538 | 13382 | part of w11 |
| w2 | w11 + WG0 holds t15 until WG1 has issued | 49,652-49,658 | 13390 | negative |
| q4 / q44 / q46 | bias regrouped by lane, 16 LDS.128 in place of 32 LDS.64; 5 / 4 / 6 preloaded | 49,995 / 49,818 / 49,924 | 13500 | negative |
| n1 / n2 | column split, all stages 64x128x32; refill late / early | 50,970-51,063 / 51,163 | 13565 | negative |

- q4: the pair of loads per 16 bytes did halve, but the chain did not get shorter; q4's loss was 650-690 per tile. I did not
  establish why (the ptxas schedule differs, and that is my first suspect).
- Column split: finish columns 0..127 of t15 first and requantise them while 128..255 still run. In a microbenchmark the first
  half is readable at 755 cycles and the second at 1,461. ptxas serialises the wgmmas (C7511) as soon as one 64x256x32 shares
  the accumulators, whatever the free registers, so h1-h4 (split at t15 only) fail the gate and were never timed.
  With 64x128x32 everywhere it compiles cleanly but loses about 1,430-1,630 cycles per tile. The bare microbenchmark
  showed the two shapes at the same rate (128.01), with 64x128x32 about 3 % more energy (three noisy pairs).

Diagnostics only, never candidates: w2f and b0f (no t13 credit wait, 72 spill bytes), e1/e4 (bias loads or refill removed,
wrong digests by design). Void: e2/e7 (ptxas deleted the wgmmas) and w3 (hung, job 13406).

## Notes for the next attempt

- SXM TOPS did not show the gain (w11 1,680-1,686, base 1,682-1,693, single runs in jobs 13500 and 13565): use SXM for cycles only.
- Shortening the main epilogue chain alone returned little. Mid's lag behind L1 moved from about 1.33 to about 2 tiles in
  several variants, which suggests Mid becomes the limiter through cons_done [inference, not tested by an ablation].

## Files

- Patch: <local-scratch>/swarm4/l12duty.patch (diff -ruN against the base, memory/ excluded)
- Final source: W/src/w1 (tpow_solver.cu md5 8e3eab1cd5063c1448b3341e725ddf4e), same as L/v/w1
- Binaries: W/bin/w11_pure, W/bin/w11_vnni; controls W/bin/base_pure, W/bin/base_vnni
- Cycle logs and traces: L/logs/run_<job>.log, L/traces/<job>/
