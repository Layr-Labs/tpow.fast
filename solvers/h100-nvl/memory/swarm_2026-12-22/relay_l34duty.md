# relay_l34duty: idle tensor-core cycles in the L3||L4+head phase

**Outcome: neutral.** The target (+5 TOPS) was not reached. The best exact change removes about 155 of ~50,235 cycles per L34 tile on SXM.
On the NVL node it measured **+1.07 TOPS** (4 pairs, 4/4 positive, per pair +1.12 / +2.04 / +0.45 / +0.67).
A sibling build with the same mechanism and a larger SXM saving (-220 cycles) measured **-0.07 TOPS** (4 pairs, 1/4 positive).
Together these do not establish a gain. +1.07 is also below the +1.5 drop threshold, and it is the better of two candidates tried.

- Remote directory: `<cluster>/tpow-swarm/relay_l34duty/`. Local sources: `<local-scratch>/swarm3/l34duty/`.
- Patch (not recommended for landing by itself): `<local-scratch>/swarm3/relay_l34duty.patch`
- NVL use: 6.6 GPU-minutes of 40 (jobs 13325 and 13326, elapsed 3:38 and 2:59).

## Where the loss is (SXM)

Pure work is 49,152 cycles per tile plus 384 for the head = 49,536. The base runs at 50,225-50,250.

1. **L4+head is the limiter.** With the L3/L4 credits removed (non-exact, job 13113) L4 runs at ~50,245 alone, L3 at ~49,480.
2. **The loss is at the tile boundary.** In one probed build (hc0k, job 13242), t=2..t=15 took 40,965 cycles for 40,960 of work. The ~700-1,200 lost cycles all sit between the end of t=15 and the end of t=1.
3. **The tensor core appears to interleave queued batches of the three warpgroups wgmma by wgmma** [inference from timings]. A head batch of 8 short wgmmas therefore finishes only with the long batch it competes with. In the base, WG2's head completes at +2,200, together with WG0's t=15 (+2,145 to +2,200).
4. **After its head WG2 needs ~900-1,100 cycles to submit t=0** (head done 1,665, submission 2,769; hc0m, job 13246). SASS shows the refill MOVs of R24-R39 waiting on the scoreboards of the REDs that still read those registers.
5. **The store-based probes of anatomy.md distort this region**: a probe store waits for the memory queue to drain. The numbers in 2-4 use clocks held in registers and stored later. Those probed builds have 4-8 bytes of spill per direction, so they are diagnostic only.

## Variants

L34 cycles per tile on SXM, light trace (`s0`). Base in the same jobs: 50,225-50,250. All variants gave the base digest hash in these runs unless noted.

| Variant | Cycles/tile | Verdict |
|---|---|---|
| Refill MOVs behind the head wgmma, split 48/64/80/96 (job 13033) | 50,264 / 50,254 / 50,260-50,281 / 50,286 | neutral to worse |
| Ablation: 15 of 16 REDs removed (non-exact, 13046) | 50,265 (50,629 with split 80) | REDs do not limit the base |
| Loop rotation, t=0 submitted at the end of the previous tile (13098, 13113) | 50,380 / 50,414 (split 80: 50,484) | worse |
| Rotation + early t=1 issue + late release, with / without gate on WG2 t=0 (13175) | 50,370 / 50,442 | worse |
| Same + second gate on WG1 (13189) | 50,469 | worse |
| Head hold until WG2's head is queued (13204) | 50,258-50,260 | neutral |
| **Head hold until WG2's head is complete, 2 commits (hj2)** | 50,071-50,084 in 13204/13212/13219/13264; 50,137 in 13272 | **-155** |
| Hold + rotation, queued / complete (13208) | 50,158 / 50,694 | less good / worse |
| Peel of t=0 and t=1 only, with hold (hc0, 13212) | 50,525 | worse; the peel alone costs ~440 |
| Peel + WG2 t=0 held on WG1's head / + WG1 on WG0's (13212) | 50,384-50,396 / 50,437 | worse than hj2 |
| Same holds inside the loop, no peel (13219) | 58,942-59,100 | spills and serialised wgmma, gate FAIL |
| Two commits per even stage (hd4, 13219) | 50,071 | neutral vs hj2 |
| WG1+WG2 park head results in SMEM, reductions after t=0 (13264) | 50,896; 51,389 without hold | worse |
| WG2 only parks (t4p, 13278) | 50,606 | worse |
| Early t=1 issue right after the slot release, with / without hold (13278) | 50,681 / 50,213 | worse / neutral |
| Early t=1 + WG2 park (13272) | 52,806 | worse |
| WG2 t=0 tail held on WG0's head (s4eg4, s4eg6, 13272) | 59,173 / 59,141 | spills, gate FAIL |
| Hold after 2 / 6 instead of 4 wgmmas (13278) | 50,478 / 50,878 | worse |
| t=1 issued by WG0 after its t=0, with / without hold (13285) | 50,145 / 50,395 | worse than hold alone / worse |
| t=1 issued by WG2, with / without hold (13285) | 50,160 / 50,232 | **wrong digests**, dropped |
| WG2 t=1 ordered after WG0 t=0; + early; + early, no hold; + early + park (13330) | 50,063 / 50,716 / 50,211 / 51,866 | no help |
| Hold with refill split 16 / 64 / 96 (13305) | 50,062 / 50,268 / 50,627 | 32 stays best |
| **Hold, 4 commits, patch source with unused switches (t4)** | 49,997-50,015 (4 runs) | **-220**, NVL -0.07 TOPS |
| **Hold, 4 commits, minimal patch (hh, hh4)** (13322) | 50,073-50,086 (4 runs) | **-155**, NVL +1.07 TOPS |

Raw traces: `l34duty/traces/<job>/`.

## What I could not explain

- Earlier t=1 loads make the phase slower when combined with the hold. I guessed that WG2 then ran ahead of WG0; the ordering variant built to test this did not help, so that guess is refuted.
- Peeling t=0/t=1 costs ~440 cycles without extra waits or accumulator moves in the SASS. All rotation variants contain this peel, so **their losses do not cleanly refute rotation**. A rotated loop without the peel was not built.
- Small code changes move the result by +/-200 cycles, as much as the effect found.

## Final candidate (hh4)

`solvers/h100-nvl/tpow_solver.cu` only, macro `TPOW_L4_HEAD_HOLD` (default 1, 0 = old code path):

- `hidden_pipe_l34_body`, `TPOW_L4_STAGE_INLINE`: t=15 is committed in four batches; WG0 waits on named barrier 5 after the first four wgmmas; WG2's `warpgroup_wait` counts are adapted (4 for the t=14 slot, 2 for the W5 slice).
- `head_epilogue_wg_opt`: WG2 arrives on barrier 5 when its head has completed.
- No allocation size or order changes. It relies on `kAdvL4` being true for routed kernels, as in the default build.

Gates:

- Compile (pure, vnni): 0 spill, 0 stack, 0 C75x, 168 registers (limit 168, base 166). The sandboxed `bwrap` build was not run for the candidate.
- Exactness on SXM (job 13323): `verify_exact_ext.py` 12/12; full 2^22 comparison with base_pure 0 mismatches in 2 repetitions; tpow-kat slices 58/58. For hh4_pure, hh4_vnni and t4_pure.
- CPU: 0.009 cores (pure, NVL). The vnni build was not timed on NVL, so its CPU use there is unmeasured.

NVL ABBA against base_pure, soaked, 4 pairs each:

| Job | Candidate | Pair deltas (TOPS) | Mean | Clock (steady) | Power (steady) |
|---|---|---|---|---|---|
| 13325 | hh4_pure | +1.119, +2.041, +0.447, +0.666 | **+1.068** | -1.54 MHz | +0.03 W |
| 13326 | t4_pure | +0.336, -0.001, -0.574, -0.039 | **-0.070** | -0.14 MHz | -0.20 W |

Logs: `<cluster>/tpow-swarm/relay_l34duty/logs/abba_13325.log`, `abba_13326.log`, `exact_hh4.log`.
Cycle counts of the candidates were measured on SXM only.

## Size of what is left in this lever

Removing the whole remaining L4 boundary loss would stop at L3's ~49,480-49,570 cycles, about 1.1-1.5 % of this phase. That is ~+7 to +9.5 TOPS at fixed clock and about half at the power cap [estimate]. This result suggests even less.
