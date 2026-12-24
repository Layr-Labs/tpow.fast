# r7_merge: 0x471 mixed bundles + dadon side 2x1, merged on ba36dfce

2026-12-22. Remote `W=<cluster>/tpow-swarm/r7_merge`. Local logs: `<local-scratch>/swarm7/merge_logs/`.
Measured unless marked [estimate]. NVL = h100-nvl-vm-1. NVL time used: 19.6 of 30 minutes.

## Result

**The merge works and is exact, but it is not faster. Neither addition is a measurable gain on the node, alone or together. Under the rule written before timing, the choice is plain ba36dfce.**

16 rounds, soaked at 67-68 C, vnni builds, both jobs pooled, no round dropped (jobs 14605 and 14614):

| Contrast | Mean TOPS | se | Rounds positive | MHz | W |
|---|---:|---:|---:|---:|---:|
| mixed bundles (0x471) - ba36dfce | +0.08 | 0.12 | 8/16 | +0.2 | +0.01 |
| side 2x1 (dadon) - ba36dfce | +0.01 | 0.11 | 7/16 | +0.1 | -0.02 |
| **merged - ba36dfce** | **-0.09** | 0.16 | 6/16 | -0.4 | -0.02 |
| merged - mixed bundles | -0.17 | 0.15 | 4/16 | -0.5 | -0.03 |
| merged - side 2x1 | -0.10 | 0.13 | 7/16 | -0.5 | +0.01 |
| interaction (merged - both parents + ba36dfce) | -0.18 | 0.16 | 6/16 | -0.6 | -0.00 |

- 95% range for merged - ba36dfce: -0.44 to +0.26. A gain of +0.3 is unlikely; a small loss is not excluded.
- "Do they add?" cannot be answered usefully: there are no gains to add. The interaction is not distinguishable from zero.
- Mean absolute TOPS: ba36dfce 1,294.11, 0x471 1,294.19, dadon 1,294.13, merged 1,294.03 (32 runs each). These are hot-card values, not ranked scores.

**Replicate.** The sibling r7_bases timed the same three published sources (same tpow_solver.cu md5, separately built) in job 14604, 8 rounds: 0x471 - ba36dfce -0.17 (se 0.18), dadon - ba36dfce -0.39 (se 0.15). Pooled with mine, 24 rounds: 0x471 0.00 (se 0.10), dadon -0.12 (se 0.10). This pooling was not in my rule; it does not change the decision.

## Why mixed bundles does nothing here (job 14626, 1.5 min)

I added stderr timestamps to copies of ba36dfce and 0x471 (GPU code not edited) and ran 6 full trials of each.

- Every trial has the same bundles: 5 full (65 grids), one of 5 whole grids, then **one short bundle of 11,464 units (239 of 264 visits)**. The CPU suffix was 1,080 units. The change can only act on that last bundle.
- Time from scheduling it to the end of the run: ba36dfce 20.62 ms (se 0.06), 0x471 20.65 ms (se 0.08), out of about 7,015 ms. **No time is saved.**
- At steady-state speed those 239 visits would take about 19.2 ms, so even a perfect fix is worth at most about 0.3 TOPS [estimate].
- The short bundle's size depends on how many units the CPU finishes, so it can differ on the ranked host.

Side 2x1: I measured no change in clock, power or speed. A likely reason is that it halves side weight reads but doubles side activation reads (dadon's own table: 917 to 460 GiB of W, 365 to 728 GiB of X) [not tested].

## The merge

- `git merge-file` gave no text conflicts. All of dadon's changed lines land unchanged on top of 0x471's.
- The changes meet in the supplemental part of `hidden_pipe_l34`. 0x471 sets its length to `32*P` visits. dadon groups those visits by 16 and gives each group two rows. `32*P` is always `2P` whole groups, so no short grid can leave half a row pair, and both layouts cover the same `4P` rows.
- The front side pair keeps two source readers per row, so its credit counts still match for partial grids.
- Only `tpow_solver.cu` differs from ba36dfce (md5 061763c6257d30c7af5eab7e31e37577).

## Gates on the merged tree

| Check | Result |
|---|---|
| gate.py, pure and vnni (14577) | PASS, errors 0: 0 spill bytes, 0 stack, 0 C75x, max 167 registers (side L34: 161) |
| Sandboxed ranked build, host test (14577) | rc 0, 0 C75x; host test OK |
| verify_exact_ext, SXM (14578) | 12/12 on pure, vnni, bwrap |
| Full 2^22 against base_pure, SXM (14578) | 0 mismatches, 2 runs each on all three builds; 58/58 tpow-kat slices |
| 147 edge sizes, SXM (14579, 14580, 14581) | 0 mismatches on vnni, bwrap, pure |
| NVL output hashes | agree across the four trees in all 16 rounds |
| CPU cores, vnni | **mean 1.982, max 1.984: just over our 1.98 gate**. ba36dfce and both parents read the same (1.982 mean) |

- The edge list covers bundle and grid boundaries, the 34-visit threshold where the short grid enters the pipeline, and short last grids after 1 to 160 full grids. Script: `W/edge2.py`.
- The two parents and ba36dfce passed 12/12 and the full 2^22 on vnni only (14582).
- The CPU overrun is inherited from ba36dfce's host code, which targets about 1.98-1.99 cores. The contract limit is 2.0, so the margin is thin.

## Deviations

- The first timing job waited for 12/12 and 2^22, but it overlapped the edge-size jobs, which passed while it ran.
- The second timing job was submitted before I read any round of the first.
- The official harness was not run on the merged tree, because it failed the selection rule.

## Recommendation

- Do not submit the merged tree in preference to ba36dfce. The ranked spread between these trees (1,303.70 to 1,304.20, one draw each) is within run-to-run noise.
- Neither patch is worth porting to base5 on this evidence.

## Files

- Merged source: `<local-scratch>/swarm7/merge_src/` (10 files)
- Patch against ba36dfce: `<local-scratch>/swarm7/merge.patch` (checked: reproduces the merged source with `patch -p1`)
- Remote: `W/src/merged`, `W/bin/merged_{pure,vnni,bwrap}`, `W/RULE.txt`, `W/pool.py`, `W/logs/{nvl_14605,nvl_14614,diag_14626}.log`
