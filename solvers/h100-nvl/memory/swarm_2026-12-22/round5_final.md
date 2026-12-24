# final5: integrated tree on base c526d140

2026-12-22. Remote `W=<cluster>/final5`. Local logs: `<local-scratch>/swarm5/final_logs/`.
Everything is measured unless marked [estimate]. NVL = h100-nvl-vm-1. NVL time used: 25.9 of 45 minutes.

## Result

**The final tree is c526d140 plus one change: the L1||L2 atomics move (`port_duty`).** The weight split and both harvested levers were left out.

| Against | Soaked, vnni builds, 10 fresh rounds (job 14385) | Official harness, ranked builds, cooled card (job 14386) |
|---|---|---|
| c526d140 | **+0.70 TOPS**, se 0.12, 10/10 positive | +1.2 (2 runs each) |
| f2 | **+1.18 TOPS**, se 0.15, 10/10 positive | +2.6 (2 runs each) |

- Harness medians of the final tree: 1,306.11 and 1,307.66. **Do not read these as ranked scores**: c526d140 itself gets 1,305.1 to 1,306.3 here, against about 1,303 on the ranked host.
- **Promotion (above 1,305.888) is unlikely [estimate].** 1,303 plus the gain measured here is about 1,303.6 to 1,304.3, some 1.6 to 2.3 short.

## Base decision: c526d140

- Rules check in base.md: no violation found. I did not repeat it.
- It is not worse than f2 here. Qualification: +0.22 over 11 pairs. This session: +0.48 (se 0.14, 9 of 10 rounds) soaked, and +1.4 in the harness.
- So its lead over f2 is real on this node but smaller than the ranked +2. The two sources disagree on size, and I do not know why.

## Selection (NVL job 14331, 3 rounds, 67 C)

Rule written in `RULE.txt` before any timing of a stacked tree: drop a port only if the stack minus the tree without it averages below -0.3; add a lever only if it beats the stack by at least +0.4 and in 3/3 rounds.

| Contrast | Rounds (TOPS) | Mean | se | Decision |
|---|---|---:|---:|---|
| both ports - duty alone | -0.32 +0.13 -0.74 | -0.31 | 0.25 | **split dropped** |
| both ports - split alone | -0.22 +0.06 -0.32 | -0.16 | 0.12 | duty kept |
| duty alone - c526d140 | -0.16 -0.09 +0.66 | +0.14 | 0.26 | final tree |
| split alone - c526d140 | -0.26 -0.02 +0.25 | -0.01 | 0.15 | |
| both ports - c526d140 | -0.48 +0.05 -0.07 | -0.17 | 0.16 | |
| relaxed polling, on both ports | +0.52 -0.25 -0.09 | +0.06 | 0.24 | rejected |
| weight strips, on both ports | +0.73 -0.21 +0.02 | +0.18 | 0.28 | rejected |

- **Dropping the split was a borderline call**: -0.307 against a limit of -0.3, on 3 rounds. It measured +0.35 alone over 16 pairs in port_split. What the data support is that it does not visibly add to the duty change, not that it hurts.
- The levers were timed only on top of both ports, not on the final tree.
- The weight strips as harvested failed the register gate (96 spill bytes, in `hidden_pipe_l12<1,2,false>`). I timed a version with one shared base address (`src/sd4b`), which passes.

## Gates on the final tree

| Check | Result |
|---|---|
| gate.py, pure and vnni (job 14389) | PASS: 0 spill bytes, 0 stack, 0 C75x, max 166 registers |
| Sandboxed ranked build (14389) | rc 0, 0 C75x |
| Binaries | The timed ones are port_duty's f101 builds. A fresh build from `W/src/final` gives identical disassembled GPU code; vnni and ranked builds are also identical to each other |
| Host test | OK |
| verify_exact_ext, SXM (14238) | 12/12 for pure, vnni, bwrap, including a range across 2^40 |
| Full 2^22 against base_pure, SXM (14238) | 0 mismatching units, 2 runs each, 58/58 tpow-kat slices. 2^22 is not a multiple of the K=65 bundle |
| 42 sizes around the bundle boundaries, SXM | **Not run on this exact tree.** Passed for both ports together (14352: 0 mismatches, vnni and bwrap). Job 14387 for the final tree is queued behind another user (expected start 11:40 UTC) |
| CPU cores, max | vnni 1.961 (limit 1.98); ranked build 1.60 |
| GPU memory, NVL | 54,773 MiB, same as c526d140 (f2 67,841) |
| tpow_init, ranked build, NVL | 0.6 s (limit 30 s) |

Exactness of the final tree comes from port_duty's job. I checked its log and the source checksum and did not rerun it: SXM was full.

## NVL confirmation (job 14385, soaked, 67-68 C, palindromic rounds)

| Round | final - c526d140 | MHz | W | f2 - c526d140 | final - f2 |
|---|---:|---:|---:|---:|---:|
| 1 | +0.41 | -2.1 | +0.21 | -1.21 | +1.62 |
| 2 | +0.63 | -2.2 | -0.16 | -0.42 | +1.05 |
| 3 | +1.25 | -1.7 | +0.10 | -0.12 | +1.37 |
| 4 | +0.35 | -2.4 | -0.15 | -0.21 | +0.56 |
| 5 | +0.73 | -2.5 | -0.05 | -0.34 | +1.07 |
| 6 | +0.94 | -2.1 | +0.08 | -0.38 | +1.31 |
| 7 | +1.30 | -2.7 | -0.06 | -0.82 | +2.12 |
| 8 | +0.57 | -1.6 | -0.00 | +0.02 | +0.55 |
| 9 | +0.67 | -2.5 | -0.14 | -0.20 | +0.87 |
| 10 | +0.11 | -0.5 | -0.15 | -1.17 | +1.28 |
| **Mean** | **+0.70** | -2.0 | -0.03 | -0.48 | **+1.18** |

- Each round has two runs per tree. All output hashes agree within every round.
- The final tree against c526d140 in every job so far: +0.51 (11 pairs, port_duty), +0.14 (3, screen), +0.70 (10, here). All 24 average +0.54. The +0.70 is the unselected figure; +0.5 to +0.7 is the fair range.
- The gain comes at a lower clock and equal power, so it is more work per cycle.

## Official harness (job 14386: full protocol, no overrides, sandboxed, `official: true`)

2 warm-ups + 5 measured trials of 2^22 units. One job, in this order.

| Run | Build | Measured trials (TOPS) | Median | W | MHz | C, all trials | CPU max |
|---|---|---|---:|---|---|---|---:|
| 0 (hot, excluded) | c526d140 | 1305.54 1297.14 1300.19 1301.50 1302.14 | 1,301.50 | 368-370 | 1370-1376 | 65-60 | 1.60 |
| 1 | c526d140 | 1305.49 1305.11 1304.63 1305.61 1304.35 | 1,305.11 | 366-370 | 1375-1381 | 58-59 | 1.60 |
| 2 | **final** | 1306.11 1306.36 1306.73 1304.75 1304.77 | **1,306.11** | 366-369 | 1376-1386 | 57-58 | 1.60 |
| 3 | f2 | 1306.05 1303.42 1303.64 1304.32 1303.54 | 1,303.64 | 366-370 | 1372-1384 | 57-58 | 1.50 |
| 4 | f2 | 1304.52 1304.98 1304.17 1305.15 1307.17 | 1,304.98 | 365-369 | 1373-1381 | 56-58 | 1.50 |
| 5 | **final** | 1308.90 1307.66 1307.90 1306.75 1306.21 | **1,307.66** | 366-368 | 1377-1384 | 56-58 | 1.60 |
| 6 | c526d140 | 1306.29 1306.67 1306.55 1305.82 1304.99 | 1,306.29 | 365-369 | 1379-1385 | 57-58 | 1.60 |

- Audits: 0 mismatches in all seven runs (7,182 audited and 512 conformance units each). Init 0.6 s in every trial.
- Run 0 was excluded in advance, because the card is still hot from the job before.
- Means of the medians: final 1,306.88, c526d140 1,305.70, f2 1,304.31. The card drifted up by about 1.3 over the job; the symmetric order (runs 1-6) cancels a steady drift.
- Two runs per build is weak evidence on its own. It agrees in sign with the soaked runs.

## Recommendation

- **Over c526d140: +0.5 to +0.7 TOPS.** High confidence that it is positive on this node.
- **Over f2: about +1.2 soaked, up to +2.6 in the harness.** High confidence that it is positive.
- Use this tree as the new working base. As a submission it probably beats c526d140 slightly, but about 2 TOPS more are needed for promotion [estimate].
- Best use of more NVL time: the split on top of the final tree with 8 or more pairs, since its rejection was borderline. It is worth +0.35 at most.

## Files

- Final source: `<local-scratch>/swarm5/final_src/` (10 files, no memory/). It should replace all top-level files of `solvers/h100-nvl/`, not be laid over them.
- Patch: `<local-scratch>/swarm5/final.patch` (checked: applies to clean c526d140 with `patch -p1` and reproduces the final source). Only `tpow_solver.cu` changes.
- Remote: `W/src/final`, `W/bin/final_{pure,vnni,bwrap}`, `W/logs/`, `W/out/`, `W/RULE.txt`.

```
5677acdc0ed4189756ca7d0a884bbfb0 amx_policy.h
6c1adbbde41c00cdcf638e770eb98f6d amx.cpp
4221911908367a2660d7304bdf53eda1 amx.h
34c431b91170df4ac4755c553d513fa9 embed_panel_v4.cuh
5a671b097b2283e086277c3e8c853ab8 engine.cuh
f7226e856c3c4c51e058fe58d20a728b parc4_perm.cuh
b97f0f914b951d0ae1174e795ca31b46 schedule.cuh
3cdbc3c9446d6f0769381053e2c4bef9 tpow_device.cuh
634897a65a5d10037e747dc9e307a7de tpow_solver.cu
14baa118f4ead56731d5d497139cec86 wire_layout.h
```
