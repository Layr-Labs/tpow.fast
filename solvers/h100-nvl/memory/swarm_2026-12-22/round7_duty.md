# The L1||L2 atomics move on ba36dfce

Agent r7_duty, 2026-12-22. Everything is measured unless marked [estimate].
Remote: `W=<cluster>/tpow-swarm/r7_duty`. Local logs: `<local-scratch>/swarm7/duty_work/logs/`.

## Result

- **Keep the move: +0.33 TOPS over ba36dfce** (21 rounds in two jobs, standard error 0.09, 17 of 21 positive). The two jobs agree: +0.32 and +0.33.
- **The result is not measurably faster than base5: +0.06** (se 0.15, 9 rounds). On this node ba36dfce plus the move and base5 are tied.
- The same patch on 38fa579a gives the same speed as on ba36dfce (-0.01, se 0.15).
- All three patched trees pass the register and exactness gates. CPU use is 1.984 cores, over the 1.98 gate, but the unpatched ba36dfce uses the same.

## Porting

- The new family has neither the move nor an equivalent. The leader warp still returned the input credits at t = 6 and 14, and warp 8 (WG2) still published Y1. Their joint K+32 and OpenPath changes are in the permuter, not in this stage.
- The patch for c526d140 applies without conflicts to ba36dfce, 38fa579a and 8e6fd6d6, with identical changed lines. No hand port was needed.
- No allocation size or order changes. GPU memory in use stays 54,821 MiB.

## Gates

| Check | ba36dfce + move | 38fa579a + move | 8e6fd6d6 + move |
|---|---|---|---|
| gate.py, pure and vnni | PASS, 167 registers, 0 errors (14597) | PASS, 167, 0 errors (14598) | PASS, 167, 0 errors (14599) |
| Sandboxed ranked build, host test | rc 0, 0 C75x, OK | rc 0, 0 C75x, OK | rc 0, 0 C75x, OK |
| 12/12 and full 2^22 twice, SXM | pure, vnni, bwrap: 0 mismatches (14600) | vnni, bwrap: 0 (14608) | vnni, bwrap: 0 (14608) |
| 104 sizes around the bundle edges, SXM | vnni, bwrap: 0 mismatches (14601) | vnni, bwrap: 0 (14609) | vnni, bwrap: 0 (14609) |

- 0 spills and 0 stack everywhere. L12 Main stays at 160 registers and L4 Main at 167, one below the limit.
- Not run: exactness of the pure builds of the last two trees.

## Cycles per tile (kernel log only, vnni suffix off)

| Card | Layer pair | ba36dfce | With the move | Change |
|---|---|---:|---:|---:|
| SXM, 3 runs each (14603) | L1\|\|L2 | 49,625 | 49,502 | **-123** |
| | L3\|\|L4 | 50,067 | 50,053 | -14 (inside the run scatter) |
| NVL, 2 runs each (14607) | L1\|\|L2 | 49,693 | 49,617 | **-77** |
| | L3\|\|L4 | 50,188 | 50,175 | -13 (inside the run scatter) |

On c526d140 the move saved 139 (SXM) and 117 (NVL), so it saves somewhat less here. The timing tool needed new anchors: `W/patch_anat.py` now covers the kernel log only, not the per-stage traces.

## NVL timing (vnni builds, 67-68 C, palindromic rounds, 2 runs per build per round)

The rule was written in `W/RULE.txt` before each job: keep if the mean is positive and at least 2 standard errors. No round was dropped, and all hashes agree within each round.

| Contrast | Job | Rounds (TOPS) | Mean | se | MHz | W |
|---|---|---|---:|---:|---:|---:|
| **ba36+move - ba36** | 14606 | +1.07 +0.54 +0.75 +0.15 +0.11 +0.38 +0.40 +0.41 -0.30 +0.27 +0.55 -0.45 | **+0.323** | 0.120 | -1.85 | -0.04 |
| **ba36+move - ba36** | 14657 | -0.06 -0.48 +0.68 +0.56 +0.28 +0.74 +0.49 +0.41 +0.36 | **+0.330** | 0.129 | -2.53 | -0.03 |
| ba36+move - base5 | 14657 | +0.07 -0.46 +0.45 +0.49 -0.08 +0.49 -0.85 +0.20 +0.24 | +0.061 | 0.153 | -0.94 | +0.02 |
| 38fa+move - base5 | 14657 | -0.23 +0.53 +0.14 +0.25 +0.19 +0.61 -0.74 -0.17 -0.09 | +0.054 | 0.139 | -0.19 | 0.00 |
| 38fa+move - ba36+move | 14657 | -0.30 +0.99 -0.31 -0.24 +0.27 +0.12 +0.11 -0.37 -0.34 | -0.006 | 0.148 | +0.75 | -0.02 |
| ba36 - base5 | 14657 | +0.13 +0.02 -0.23 -0.07 -0.36 -0.25 -1.33 -0.21 -0.11 | -0.269 | 0.142 | +1.58 | +0.05 |

- Lower clock at equal power, as on c526d140: more work per cycle, not less power.
- Round 7 of job 14657 is low for all three trees against base5, so it comes from the base5 runs. It pulls every base5 contrast down.
- Unpatched ba36dfce against base5, same binaries: +0.16 in r7_bases' job 14604 and -0.27 here. Pooled over 17 rounds: -0.07, se 0.10. Adding the +0.33 puts the patched tree about +0.26 over base5 [estimate]. The direct measurement is +0.06.
- 8e6fd6d6 + move was not timed, because the siblings saw no gain from 8e6fd6d6 itself (jobs 14604, 14605).

## Limits

- **CPU: up to 1.984 cores** for every tree of this family, against 1.958-1.961 for base5 in job 14604. It comes from their host code, not from the move. r7_bases timed variants (`_c_vnni`, job 14634) that stay at 1.961; I did not combine the move with them.
- I did not measure whether the GPU waits for the host, and I did not time the ranked (bwrap) builds or run the official harness.
- NVL time: 17.5 of 30 minutes (6:53 + 0:32 + 10:06).

## For the integrator

- Put the move in any tree of this family. It is worth about +0.3.
- This node gives no reason to prefer ba36dfce + move over base5. The case for the new family rests on its ranked readings, one draw each.

## Files

- Patch: `<local-scratch>/swarm7/duty_on_ba36.patch` (`patch -p1`, paths `solvers/h100-nvl/`; checked to reproduce all three sources). Macros `TPOW_L12_CRED_W1` and `TPOW_L12_PUB_W1`, both 1 by default.

| Tree | Source | tpow_solver.cu md5 | Binaries |
|---|---|---|---|
| ba36dfce + move | `W/src/bad` | 9c499733235a04e078a0861a66239e93 | `W/bin/bad_{pure,vnni,bwrap}` |
| 38fa579a + move | `W/src/x4d` | d546ce8dec657a8ff17b751dabb60af1 | `W/bin/x4d_{pure,vnni,bwrap}` |
| 8e6fd6d6 + move | `W/src/dad` | 2e942f321f30a189fc89742c71d792f9 | `W/bin/dad_{pure,vnni,bwrap}` |

The control `W/bin/ba_vnni` links to r7_bases' build of the untouched source.
