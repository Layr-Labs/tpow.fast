# final4: integrated tree on base 36f3bc11

2026-12-22. Remote `W=<cluster>/tpow-swarm/final4`. Local logs: `<local-scratch>/swarm4/final_logs/`.
Everything is measured unless marked [estimate] or [inference]. NVL = h100-nvl-vm-1. 42.2 of 45 GPU minutes used.

## Result

- **Against the base: +2.09 TOPS** (13 of 13 soaked pairs positive, standard error 0.20).
- **Against the frontier (6691c1d control): +4.59** (8 of 8 pairs, se 0.34). Without the first round of each job, when the card was still warming: **+4.08** (6 pairs, all between 3.77 and 4.32).
- **Official harness, ranked builds, cooled card: 1,302.5 / 1,303.5 / 1,304.4** for the final tree, 1,301.9 / 1,302.4 for the base, 1,297.3 / 1,298.3 for the frontier. No audit mismatch.
- **This does not reach the promotion bar.** 1,305.888 is about 2.4 above the final tree's harness mean, and no harness run of it scored above 1,304.4.
- **The l12duty change adds nothing measurable on top of the stack.** The +1.32 it showed alone does not add.

## What is in the tree

One file differs from the base: `tpow_solver.cu` (md5 6269dbf656dabe9263737ab15551e6c4). No allocation size or order changes.

| Change | Macro | Source |
|---|---|---|
| Weight copies split in 2, Main clusters | `TPOW_W_SPLIT_MAIN=2` | stack |
| Weight copies split in 2, side pairs, L3 and L4 | `TPOW_W_SPLIT_SIDE_L34=2` | stack |
| Weight copies split in 2, side pairs, L1 and L2 | `TPOW_W_SPLIT_SIDE=2` (stack had 4) | changed here |
| L4 head hold | `TPOW_L4_HEAD_HOLD=1` | stack |
| Credits and Y1 publish moved to warp 1 of WG0 | `TPOW_L12_CRED_W1=1`, `TPOW_L12_PUB_W1=1` | l12duty |

Left out: l4epi (no candidate) and wkeep (a loss).

## How the tree was chosen

Three trees were compared: `stack2` (stack engineer's best), `f1` (stack2 + l12duty), `f2` (f1 with the L1||L2 side split at 2). **f2 is the final tree.**

| Contrast, same job | Pairs (TOPS) | Mean | se |
|---|---|---:|---:|
| f1 - stack2 (13633) | -0.06 0.05 0.47 -0.51 0.25 -0.15 0.09 | +0.02 | 0.12 |
| f2 - f1 (13664) | 1.31 0.01 0.38 -0.12 0.07 | +0.33 | 0.26 |
| f2 - stack2 (13690) | 0.46 0.71 0.96 0.80 | +0.73 | 0.11 |
| f2 - stack2 (13727, replicate) | -0.87 0.13 -0.94 0.88 | -0.20 | 0.44 |

- I tried f2 because the stack needed the same side-split correction in L3||L4.
- Before job 13690 I fixed the rule: keep stack2 unless f2 beats it by at least 0.5 with 4/4 pairs. f2 passed, and the harness runs used it.
- **The replicate did not confirm that edge.** Pooled: +0.27, se 0.27, 6 of 8. The three trees are equal within noise. f2 stays because it does not measure worse.
- stack2 is an equally valid choice with a smaller patch. It has 32 pairs against the base in total: 17 by the stack engineer (+2.21) and 15 here (+1.79).

On SXM the two changes do add in cycles (job 13643, two runs each), but this does not show up as TOPS on the NVL card. I did not establish why.

| Cycles per tile | base | stack2 | l12duty alone | f1 |
|---|---:|---:|---:|---:|
| L1\|\|L2 | 49,636 / 49,627 | 49,627 / 49,620 | 49,521 / 49,520 | 49,511 / 49,520 |
| L3\|\|L4 | 50,231 / 50,233 | 50,063 / 50,061 | 50,224 / 50,236 | 50,059 / 50,067 |

f2 itself was not cycle-traced.

## Gates on the final tree

| Check | Result |
|---|---|
| gate.py, pure and vnni | PASS: 0 spill bytes, 0 stack, 0 C75x, max 168 registers (the limit, L4 Main) |
| Sandboxed ranked build | rc 0, 0 C75x. Its disassembled GPU code is identical to the vnni build's, so the register and spill gate covers it |
| Host test | OK |
| Exactness, SXM job 13663: pure, vnni, bwrap | verify_exact_ext 12/12 each; full 2^22 against base_pure, 0 mismatching units, 2 runs each; 58/58 tpow-kat slices |
| CPU cores, max | vnni 1.968 in ABBA (limit 1.98); ranked build 1.499 in the harness |
| GPU memory | 67,841 MiB, same as the base (frontier 27,815) |
| Init | 0.59 s max in the harness (limit 30 s) |

## NVL ABBA (soaked to 66-68 C, palindromic rounds, vnni builds)

| Final minus | Job | Pairs (TOPS) | Mean |
|---|---|---|---:|
| base | 13664 | 2.83 1.63 2.64 1.08 1.64 | +1.96 |
| base | 13690 | 1.33 3.19 2.74 2.06 | +2.33 |
| base | 13727 (after selection) | 1.55 1.20 2.75 2.53 | +2.01 |
| frontier | 13690 | 6.15 4.28 4.32 4.11 | +4.71 |
| frontier | 13727 (after selection) | 6.14 3.77 4.06 3.92 | +4.47 |

- Against the base: clock -4.1 MHz, power +0.03 W (about 394 W for both). Against the frontier: clock -1.0 MHz, power -0.03 W.
- The first round of each job overstates the gap to the frontier: the card was still warming and the control sat mid-round. +4.1 is the fairer figure.
- 13727 stopped at 4 of 5 rounds on its time budget. No round was left out of the pooled means.

## Official harness (full protocol, no overrides, `official: true`, sandboxed)

2 warm-ups + 5 measured trials of 2^22 units. The leaderboard file is the local repository's (init limit 30 s). Power and clock are medians of whole-trial averages, so they are not comparable with ABBA values.

| Job, run | Build | Measured trials (TOPS) | Median | W | MHz | Max C | CPU max |
|---|---|---|---:|---:|---:|---:|---:|
| 13705, 0 (hot) | base | 1291.85 1292.61 1295.00 1299.36 1298.98 | 1,295.00 | 368.6 | 1,372 | 62 | 1.498 |
| 13705, 1 | **final** | 1304.25 1301.87 1302.31 1303.52 1302.50 | **1,302.50** | 366.2 | 1,378 | 59 | 1.499 |
| 13705, 2 | base | 1301.86 1301.29 1302.07 1301.66 1302.22 | 1,301.87 | 368.9 | 1,378 | 58 | 1.499 |
| 13735, 0 (hot) | base | 1291.09 1292.50 1295.57 1296.52 1298.79 | 1,295.57 | 369.5 | 1,373 | 62 | 1.499 |
| 13735, 1 | **final** | 1303.78 1302.28 1305.01 1303.53 1303.33 | **1,303.54** | 368.9 | 1,374 | 59 | 1.499 |
| 13735, 2 | frontier | 1298.39 1297.84 1297.10 1297.28 1297.25 | 1,297.29 | 367.0 | 1,380 | 59 | 1.750 |
| 13735, 3 | frontier | 1299.37 1298.88 1298.33 1297.67 1297.95 | 1,298.33 | 367.7 | 1,379 | 58 | 1.748 |
| 13735, 4 | **final** | 1305.75 1304.34 1304.27 1304.39 1305.27 | **1,304.39** | 368.4 | 1,373 | 58 | 1.499 |
| 13735, 5 | base | 1301.03 1302.36 1302.76 1301.88 1302.79 | 1,302.36 | 368.7 | 1,377 | 58 | 1.498 |

- Audits: 0 mismatches in all nine runs (7,182 audited units and 512 conformance units each).
- **The first run of each job is not comparable.** The card was still hot from the previous job (62-65 C). I excluded run 0 of 13735 in advance; run 0 of 13705 I excluded after seeing the drift.
- Means of the cooled medians: final 1,303.48 (3 runs), base 1,302.11 (2), frontier 1,297.81 (2). Final is **+1.4 over the base and +5.7 over the frontier**. With 2-3 runs per build these are less certain than the ABBA figures.
- Swap during job 13705: `final_bwrap` first held stack2. I replaced it with f2 while the first base run was in progress. The checksum the harness recorded for run 1 (227b7591caee...) is f2's.

## Recommendation

- **Over the base: +2.1 TOPS, high confidence** that it is positive (13/13 pairs, and three jobs that agree).
- **Over the frontier: +4 to +5.7 TOPS, high confidence** that it is at least +3.5 on this node.
- **Promotion: unlikely [estimate].** The frontier control scores 1,297.8 in our cooled harness, the same as its ranked mean of about 1,297.7. If the final tree carries over the same way it lands near 1,302-1,303.5, about 2.4 to 4 short. Earlier gains on this node have not always carried over to the ranked host.
- The tree is ready as the new working base. Submit it only if a non-promoting score is useful; otherwise find about +3 more first.
- L4 Main is at exactly 168 registers, so the next change there may spill.

## Files

- Final source: `<local-scratch>/swarm4/final_src/` (10 files, no memory/). It should replace all top-level files of `solvers/h100-nvl/`, not be laid over them.
- Patch: `<local-scratch>/swarm4/final.patch` (checked: applies to the base and reproduces the final source).
- Remote: `W/src/final` (same as `W/src/f2`), `W/bin/final_{pure,vnni,bwrap}` (same as `f2_*`), `W/logs/`, `W/out/`. `W/src/stack2_copy` is the smaller alternative. Jobs 13691 and 13692 built and checked that copy under the name `final` before the choice changed; the final tree's own gates are jobs 13662 and 13663.
