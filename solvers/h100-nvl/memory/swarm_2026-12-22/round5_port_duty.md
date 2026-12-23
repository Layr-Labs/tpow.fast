# port_duty: our two boundary changes on c526d140

Agent port_duty, 2026-12-22. Measured unless marked [estimate] or [inference].
Remote: `W=<cluster>/port_duty`. Local work: `<local-scratch>/swarm5/duty/`.

## Result

- **(a) L1||L2 atomics: kept.** It removes 139 cycles per L12 tile on SXM and 117 on the NVL. On the NVL it scores **+0.51 TOPS** over the clean c526d140 (11 pairs, 10 positive, standard error 0.11). That is real but small: on 36f3bc11 the same change gave +1.3.
- **(b) L4 head hold: dropped.** The base already covers it. None of the three ways I tried to add our hold lowers cycles on SXM; two add 260-370.
- The candidate is `f101`: one file changed, tpow_solver.cu. No allocation size or order changes.

## How the new base handles the boundary

- **L4.** WG0 submits t=14 only after WG2 has submitted t=15 (barrier 9). WG0 submits t=15 only after WG2's head batch is queued (barrier 10). WG1's t=15 follows WG0's t=14 (barrier 4). So the head no longer competes with WG0's t=15, which is what our hold was for.
- Lag from WG0's t=15 completion to WG2's next t=0 submission: +107 cycles here (SXM trace, job 14172). On 36f3bc11 it was +1,072 (NVL trace, anatomy.md), so the two figures come from different cards.
- L34 on SXM is ~50,100 cycles per tile. 36f3bc11 ran at 50,225-50,250, and with our hold at 50,061-50,086.
- **L1||L2.** Still the old scheme: the leader warp returns the input credits at t=6/14, and warp 8 (WG2) waits on barrier 5 and publishes Y1. Port (a) applies. The leader must keep the new epoch wait and the extra arrival on the t=15 barrier, because that arrival has to follow its own expect_tx.
- No barrier id conflicts: (a) reuses barrier 5 with the same count. Barrier 5 is free in L4.

## Cycles per tile, uninstrumented tiles (kernel log only)

SXM. Each row is compared with the control in the same jobs; one run scatters by about +/-30. L34 runs sometimes contain single bundles ~100 cycles longer, in the control too.

| Build | Change | Runs | L12 | L34 | Verdict |
|---|---|---|---|---|---|
| c0 | clean c526d140 | 5 | 49,725 | ~50,126 | control, jobs 14228, 14229 |
| **f101** | **(a): credits + publish on warp 1** | 6 | **49,586 (-139)** | 50,102 | **kept** |
| f001 | (a): publish only | 6 | 49,579 (-146) | 50,105 | same as f101 on SXM |
| c0 | clean c526d140 | 4 | 49,756 | 50,099 | control, jobs 14192, 14193 |
| a100 | (a): credits only | 2 | 49,668 (-88) | 50,095 | part of f101 |
| a111 | (a) + L2's Y1 prefix credit on warp 1 | 2 | 49,608 (-148) | 50,101 | no better over all 8 runs (49,618), dropped |
| h1 | (b): all of WG0 t=15 waits until the head completes | 2 | 49,740 | 50,371 (+272) | worse |
| h2 | (b): base wait, plus second half of t=15 waits for completion | 2 | 49,740 | 50,097 (-2) | neutral |
| h3 | (b): first half free, second half waits for completion | 2 | 49,754 | 50,481 (+382) | worse |
| l1t | (a) + leader issues next t=0 after its own t=15 | 2 | 50,893 (+1,143) | 50,114 | worse, 112 spill bytes |
| p34 | (a) + same publish/credit move for Y3 in L3||L4 | 2 | 49,636 | 50,115 | no effect |

l1t and p34 ran in job 14203, whose single control run was 49,750 / 50,092.

NVL node (job 14260, 67-68 C, 2 runs each):

| Build | L12 | L34 |
|---|---|---|
| c0 | 49,692 | 50,166 |
| **f101** | **49,574 (-117)** | 50,158 |
| f001 | 49,636 (-56) | 50,164 |
| h2 | 49,686 | 50,122 (-44) |

- On the NVL the credit move does add something (f101 against f001: -62, two runs each).
- h2's -44 on the NVL lies outside the 50,144-50,173 range of the six runs with unchanged L34 code. It is worth about +0.2 TOPS at the cap [estimate], too little to resolve, so I did not time it.
- Light traces of L1 and L2 (job 14172, one run each, with the a111 build): loss per tile 747 to 534 (L1), 778 to 600 (L2), 791 to 638 (Mid).

## NVL timing: vnni builds, soaked at 67 C, interleaved ABBA against c0_vnni

| Job | Candidate | Pair deltas (TOPS) | Mean |
|---|---|---|---|
| 14244 | **f101** | +0.932 +1.003 +0.424 +0.868 +0.122 +0.544 | +0.649 |
| 14265 | **f101** | +0.575 +0.413 -0.180 +0.614 +0.318 | +0.348 |
| 14243 | f001 | +0.427 +0.024 +0.051 +0.085 +0.628 +0.887 | +0.350 |
| 14265 | f001 | +0.928 +0.808 +1.244 -0.427 +0.378 | +0.586 |

- **f101, all 11 pairs: mean +0.512, median +0.544**, sd 0.35, clock -1.64 MHz, power +0.01 W.
- f001, all 11 pairs: mean +0.458, median +0.427, sd 0.50, clock -0.57 MHz, power +0.08 W.
- No pair was left out. **The two candidates cannot be told apart in TOPS.**
- Choice: before any NVL run I had named f001 as primary, since SXM showed a tie and it is the smaller change. I switched to f101 because of its lower NVL cycle count (and its first ABBA was also higher). The f101 pairs run after that switch average only +0.35.
- The size fits a pure duty gain: 117 cycles on half the run is ~+1.5 TOPS at fixed clock, and about a third of it comes back at the cap [estimate].
- I do not know why the same change gave +1.3 on 36f3bc11. NVL cycles were not measured there.
- The pure and bwrap builds were not timed on the NVL.

## Gates for f101

- gate.py PASS (pure, vnni): 0 spills, 0 stack, 0 C75x, max 166 registers. L12 Main 160 and L4 Main 163, as in the clean tree.
- Sandboxed ranked build: rc 0, 0 C75x. Host test OK. (job 14227)
- SXM exactness, job 14238: 12/12 for pure, vnni and bwrap; full 2^22 against base_pure, 0 mismatching units, 2 runs each; 58/58 tpow-kat slices. EXACT22 PASS. f001 pure and vnni also pass (job 14239).
- CPU, vnni on the NVL: 1.961 cores max, control included (limit 1.98).

## Files

- Patch: `<local-scratch>/swarm5/port_duty.patch` (checked: applies to the clean tree and reproduces the final source).
- Final source: `W/src/final` (tpow_solver.cu md5 634897a65a5d10037e747dc9e307a7de). Both macros default to 1: `TPOW_L12_CRED_W1`, `TPOW_L12_PUB_W1`. With both at 0 the old paths compile (f000_pure); that build was not run.
- Rejected variants: `W/src/cand`, `W/src/cand2`.
- Binaries: `W/bin/f101_{pure,vnni,bwrap}`, controls `W/bin/c0_{pure,vnni}`.
- Logs: `W/logs/{build,cyc,exact,abba}_<job>.log`, copies in `duty/logs/`.
- Cycle tooling for this base: `duty/patch_anat.py` (anchors adapted) and `duty/cyc.py` (no numpy needed).

NVL time: 14.1 of 25 minutes (218 + 217 + 62 + 346 s).

## Combining with the weight split

The patch touches no copy instructions, so it should merge with the port_split work, but I did not build or time the combination. On 36f3bc11 our hold paid only together with the split. If the split lands here, h2 is the one hold variant worth another look.
