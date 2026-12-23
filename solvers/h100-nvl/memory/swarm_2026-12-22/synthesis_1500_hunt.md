# Swarm 1 synthesis: routes from 1299 to 1500 TOPS on the H100 NVL

Date: 2026-12-22. Inputs: 28 reviewed ideas from 9 lenses (the memory lens returned none), each with an archaeology review and a refutation; the digests `map_*.md`; spot checks against the repo. Labels: **[measured: source]** is a number I read in the notes or code; **[estimate]** is arithmetic by me or a reviewer. Paths under `solvers/h100-nvl/memory/` are shortened to `README` and `PP` (power_physics.md).

## 1. Verdict

No idea in this swarm survives as a route to 1500. After review the surviving directions sum to roughly +4 TOPS of expected value [estimate], and about +70 TOPS if every one of them hit its ceiling at once, which no reviewer believes.

Three findings explain why, and they matter more than the ranking.

**1. The "14% idle tensor cores" premise was wrong.** Thirteen of the 28 ideas were built on `1299 / (1.0812 x 1402 MHz) = 0.857`. That ratio is not duty.
- Tensor kernels on the NVL run at a fixed 0.905-0.912 of the NVML clock, with 1 SM at 97 W as well as 132 SMs at 395 W [measured: PP §1, lines 11-16].
- A bare pure-SMEM wgmma loop with no stalls reads 0.906 on the same scale: 1,490.76 TOPS at NVML 1,522.5 MHz, 99.40% of the tensor floor [measured: PP §13.1 row A0].
- The solver's steady phases run at 99.24% (L1||L2) and 97.19% (L3||L4+head) of the tensor floor [measured: README Round 62, lines 1455-1458].
- The harness clock is a per-trial mean over a sampler window that starts before `RUN` and ends after the 0.5 s exit grace [code: `src/bin/tpow-bench.rs:796-803, 951-952`; `src/harness/gpu.rs:408-418`; `src/harness/worker.rs:19, 556`].

**2. The "32 W under the cap" premise is mostly a telemetry artefact.** `power_w_median` is the median over trials of a per-trial mean [code, same lines]. On the user's NVL node the solver's trimmed steady state is 394.13 W, 393.96 W by the energy counter [measured: README:1246], and a perfectly flat synthetic wgmma load settles at 392.4 W [measured: PP §9.1]. The real distance to the cap there is about 6 W, and a flat load does not close it.

**3. A dense one-MAC-per-MAC design has a measured ceiling just under 1500 on this node.** The bare loop, with zero data movement and no epilogue, gives 1,480.21 TOPS with random weights and 1,490.76 with ordered weights at the 400 W cap [measured: PP §13.1]. The solver on the same soaked node is at about 1,286-1,287 [measured: README Round 63]. The ranked host scores about 1% higher than the node for the same code (1,299.4 against about 1,286), which puts its bare roofline near 1,495-1,506 [estimate]. So 1500 by scheduling, duty or plumbing alone would need essentially all data movement to cost nothing.

The consequence: a real 1500 must come from fewer physical tensor MACs per canonical op, from lower joules per MAC, or from a different measurement regime. The fixed-W, width, ISA and toggle lenses closed the first two by argument and prior measurement, and I found no hole in those closures (section 5). The 1500 report itself is hearsay that nobody checked (section 6).

## 2. Ranked table

Ranked by gain x probability. Gains and probabilities are my merged estimates, set from the reviewers' revised figures; all are [estimate].

| # | Direction | Lenses merged | Gain (TOPS) | p | EV | Status | Probe hardware |
|---|---|---|---:|---:|---:|---|---|
| 1 | Re-price data movement at HEAD and measure the ranked-protocol dense roofline | isa, governor, toggle, fixedW, (memory: empty) | 15 | 0.12 | 1.8 | probe_first | NVL 400 W |
| 2 | Is the ranked host's plateau really at the cap? (all "32 W / governor / flatten" ideas) | fixedW, width, isa, toggle, governor, timeline, hetero, accountant, wild | 40 | 0.03 | 1.2 | probe_first | none, then NVL |
| 3 | L4 issue-order fix (`TPOW_L4_DEFER_ISS`, try-then-defer) | toggle, timeline, wild, hetero, accountant, fixedW | 6 | 0.12 | 0.7 | probe_first | SXM, then NVL |
| 4 | Calibrate the currency: probe A/A scatter and the clock-versus-power exponent | governor, width, wild | 4 | 0.07 | 0.3 | probe_first | NVL 400 W |
| 5 | Remaining pass-boundary notches (about 20 per trial at K=33) | fixedW, timeline, wild | 3 | 0.05 | 0.15 | probe_first | NVL 400 W |

## 3. Per-direction reasoning

### 3.1 Data movement at HEAD, and the roofline under the ranked protocol

This is the only pool large enough to matter, and the only one where the evidence is stale and not negative. The gap between the bare loop and the solver on the same node is about 200 TOPS [estimate from two measured values]. The one existing decomposition was taken on commit `586c414`, before 4x4 clusters and the split pipeline. It attributed the then 229.5-TOPS gap as follows [measured: PP §13.1]:

| Piece added | dTOPS |
|---|---:|
| W delivery, L2 to SMEM | -115.86 |
| X delivery, L2 hit | -31.00 |
| X read from HBM | -34.37 |
| Epilogue ALU | -15.76 |
| Y store to L2 | -13.09 |
| Y write to HBM | -19.38 |

Tensor-core utilisation stayed at 98.5-99.6% through the whole ladder, so the loss is clock given up to power, not stalls.

Three reviewers independently named "repeat the ladder at HEAD" as the one missing number. The proposers' own gain claims did not survive.

My reasons for a low probability:
- Byte counts are already near structural minima [estimate]. A 192x256 tile ingests 448 bytes per K-step for 49,152 accumulators, against a floor of `2 x sqrt(49,152)` = 443. With a 16-CTA cluster, 4x4 minimises L2 bytes per CTA at 112 per K-step. The toggle lens reached the same bound (109.7 of 110.9 MACs per ingested byte).
- The notes' energy law over-predicted: halving W L2 reads predicted about 20 TOPS and delivered +4.1 [measured: PP §13.2; flagged in `map_power_b.md` §6 item 4].
- Documented sub-ceilings are small: Y2-to-X3 HBM round trip +10.97 TOPS (one pair); X1 read +19.11 and L12 ring leak +6.36 per pass, so about half that per run [measured: PP §18.1, §22.1].

The second half of the probe is cheap and decisive for the whole campaign. The bare-loop figure exists only for a soaked 69 C die. The ranked protocol starts each trial at or below 55 C and runs about 7 s, and one control binary scored 1,274.4 TOPS at 52 C against 1,263.4 at 64 C [measured: `map_infra.md` pitfall 2]. If the cool-start bare roofline is below about 1,520, no dense design reaches 1500 and plumbing work should be judged only against the +10 to +20 it can realistically return.

**Disagreement.** None on the probe. On value, the archaeologist scored the parent idea 3 TOPS at p 0.03 and the refuter 6 at p 0.10. I side with the measured over-prediction of the energy law and keep the realistic gain at 15.

### 3.2 The ranked host's power plateau

Nine lenses proposed a version of this: characterise the governor, flatten the power envelope, re-arm the start-up transient, land the load. All nine reviews agree the premise fails on the user's node. Flat load 392.4 W, solver 394 W, so the residual 6 W is the controller's own margin. The specific fixes were also tried:
- cluster desync, -6.913 TOPS on a ranked run [measured: README:413];
- strict lockstep, -3.137 TOPS ranked [measured: README:1058];
- notch removal, already shipped, +3.8 TOPS [measured: README:1239];
- pauses and gating: a 45.7 us low-occupancy kernel per bundle cost 11.18 MHz and 6.84 TOPS [measured: PP §17.2], and short trials are only 0.7-1.5% faster, not 5% [measured: README:64-66].

What keeps it on the list is one unread quantity. The ranked host (bare metal, driver 595.112.07) has never had its steady-state power read. The notes themselves assert it runs "30 W below the cap" [README:1360], and two observations do not fit the pure-artefact model: the 354.78 W builds, and the 354.09 to 370.30 W step that bought only +4.3 TOPS [measured: PP §21.1]. If the ranked plateau really sat near 370 W, recovering it would be worth 40-60 TOPS at the notes' 1.4-2 TOPS per watt [estimate]. I put that at 3%.

**Disagreement.** The fixedW archaeologist and the wild refuter say probe first; the other reviewers say drop. They also offer two different artefact mechanisms: a lagging `power.draw` during the ramp (recalled driver behaviour, unverified) and a 0.5-0.7 s idle tail after the last digest (derived from the harness code). Both fit the ranked points to within a few watts. The free check below separates them, so I keep one zero-GPU probe and no build work.

### 3.3 L4 issue-order fix

This is the single located duty loss. In `L4_Main44`, warpgroup 0 issues tile t+1's TMA before submitting stage t's eight wgmma. It blocks 1,453 cycles per tile on `wait_empty`, and L3 idles 3,438-3,462 cycles per tile waiting for it [measured: README:1459-1463, job 11430]. The notes list `TPOW_L4_DEFER_ISS` as their top untested lead [README:1486], and no such macro exists in the source [verified by grep].

The ceiling is about 96 ms, or 1.4% of the run [estimate]. The measured exchange rate at the cap returns about half of a duty gain as lower clock (+0.64% MACs per cycle cost 4.2 MHz) [measured: PP §15.4]. That leaves +5 to +9 TOPS.

**Disagreement.** Four archaeologists say probe first; the refuters say drop as sub-1% polishing. Both sides cite measurements. The refuters' counterexamples are neighbours, not this change:
- deferred `issue_tile(1)`, -0.985 to -1.190 TOPS [README:756];
- early t=1 issue, -40.24 and -9.93 TOPS [PP:269];
- issuing after commit cost +450 cycles when WG0 blocked on the full GMMA queue [README:514];
- `WG0_LATE_ISS15`, -1.0 to -9.8 TOPS, SXM only [README:1483].

The wild refuter also attributes the bubble to the head epilogue (2,161 cycles on WG0), not to issue order; the archaeologists point to the cycle-for-cycle match between the 1,517-cycle WG0 lag and the 1,453-cycle stall in the same job. I side with the archaeologists on running a gate-1 anatomy, because it is nearly free, and with the refuters on expectations: this is polishing, not a route to 1500.

### 3.4 Calibration of the measurement currency

Every watt-to-TOPS conversion in the swarm used a different exponent. Reviewers' fits from existing pairs give a clock elasticity of 0.27 to 0.72 [estimate from measured pairs in PP §9.1, §13.1, §15.4 and `graph_sched_nvl.md:42-43`]. The existing 64-SM fixed-clock probe has also mispredicted: two variants read +9.5 W on the NVL yet lost only 0.31 and 2.95 TOPS at the cap, and its own repeats disagree by up to 2.8 W [measured: `map_infra.md` §4; PP §14]. This is tooling; it is worth one job because direction 1 depends on it.

**Disagreement.** The governor archaeologist says use 0.54 and skip the sweep; the governor refuter says 0.5 with a 0.4-0.7 range; the wild refuter wants the SM-count sweep regardless; the width refuter notes a `-pl` sweep needs rights that may be absent. I side with the existing measured pairs: do the A/A calibration, and sweep only if a later decision turns on the exponent.

### 3.5 Pass-boundary notches

About 20 pass boundaries per trial remain at K=33. Reviewers' estimates of the total cost range from 1.7 to 5 TOPS. Removing them needs either the single-pass pipeline, which lost 136.8 TOPS [measured: PP §22.2], or larger K, where K=36 gained +4.2 to +4.4 on the node and lost 3.05 ranked [measured: README Round 60]. `map_readme_h.md` notes that the node's K sweep was confounded by an L2 placement trough worth 4.5-6 TOPS, and that the "32 GiB TLB cliff" explanation is weakly supported. The only cheap action is to integrate the clock dip across one boundary.

**Disagreement.** None of substance.

## 4. Probe plan

Ordered by cost. The NVL node is the user's `h100-nvl-vm-1` (`srun --nodelist=h100-nvl-vm-1 --gpus=1`); it enforces the 400 W cap, so it is the only place power effects are real. SXM is for exactness and compile gates only. Nothing here touches the ranked runner beyond reading results of submissions already made.

**Step 0, no GPU time.**
- 0a. Ask the person who reported 1500 for four fields of their `score.json`: `official`, the unit count, `sm_clock_mhz_median` with `power_w_median`, and `cpu_cores_max`. Compute `eff = TOPS / (1.0812 x clock)`. A dense design on the ranked host cannot read much above 0.87 on this scale [estimate from the measured 0.906 ceiling and the frontier's 0.856].
  - `eff` of 0.93 or more: fewer physical tensor MACs per canonical op, or ops done elsewhere.
  - `eff` near 0.86 with a clock near 1,600 MHz: lower joules per MAC.
  - Not official, or a short run, or another card: the target is not comparable.
- 0b. From any existing ranked `run.json`, read per trial `samples`, `power_w_max`, `power_w_mean`, `sm_clock_mhz_min`. No `results/` directory exists in the local checkout [verified], so this needs the submission records or the cluster's harness outputs. Direction 2 is closed if `power_w_max` is at least 392 W; `samples - 10 x trial_seconds` of 6 or more confirms the idle tail.
- 0c. In existing `eval_c71_v2.py` logs on the cluster, compare `FULL[...]` with `SS[...]` power and clock for one HEAD binary.

**Step 1, about 5 GPU-minutes on the NVL.** One unmodified official-protocol run with a side logger at 20 ms (`power.draw`, `power.draw.instant` if exposed, `clocks.sm`, temperature) and the energy counter around each trial. Add `final_pure` at 2^20, 2^21 and 2^22 units from the same start temperature.
- Close direction 2 for the node if interior power is at least 388 W.
- Close every start-transient idea if the fitted wall-time intercept is under 30 ms.

**Step 2, about 15 GPU-minutes on the NVL.**
- Bare 132-SM pure-SMEM loop for 7 s from a start at or below 55 C, and again soaked.
- The §13.1 ladder (A0, A3, A4, A5, A8) on `hidden_pipe_l12` and `hidden_pipe_l34` at HEAD, windows of at least 5 s, two ABBA passes, slab padding held fixed.
- Six interleaved A/A runs of `sat0_power_probe.cu` for scatter.
- Stop all plumbing work if the cool-start roofline is under about 1,520 and W delivery at HEAD is under about 40 TOPS.

**Step 3, only if wanted as polishing.** L4 try-then-defer issue.
- Compile gate on SXM: at most 168 registers, zero stack, no C751x warning; then the bit-exact suite.
- Per-warpgroup clock64 anatomy on the NVL. Continue only if `wemp_oth` falls below 400 cycles and L34 drops at least 500 cycles per tile.
- Two to four soaked ABBA pairs on the NVL.

**Step 4, optional.** A `-pl 400/350/300` sweep if permitted in the VM. Restore 400 W afterwards: the harness gates the limit to within 1 W.

## 5. Dropped ideas

| Idea (lens) | Reason |
|---|---|
| Fixed-W algebra and W re-encoding closure (fixedW) | Accepted as a closure; every family already costed or measured (sparse -13.61% [measured: README:365]). |
| Work-conserving scheduler, +110 (fixedW) | Its own kill case is met: bare loop 0.906, solver 0.896-0.903; mixing layers on a die half lost 3.83% and 136.8 TOPS. |
| Flatten instantaneous power, +60 (fixedW) | Merged into direction 2; the 32 W gap is mostly averaging. |
| Unsigned activations, U8xS8 hidden layers (width) | Run exact on the NVL: 0/4 pairs, -4.798 and -2.829 TOPS [measured: README:812]. |
| "14% of wall time is tensor idle" histogram (width) | Duty measured directly at 97-99%; the 368 W match is a coincidence. |
| Recover governor margin, +30 (width) | Merged into direction 2. |
| Roofline then remove the duty gap, +100 (isa) | Bare loop and ladder exist; the gap is energy, not duty. Residue is direction 1. |
| U8xU8 with row-sum correction (isa, accountant) | Raw -0.89 W, +1.51 W net of compensation [measured: PP §11]; full solver -0.05% to -0.73% [measured: README:364]. |
| Flatten the envelope by re-phasing halves, +40 (isa) | Needs 32 MiB of W per 30 MiB L2 half, the measured thrash case. |
| Map the governor, +57 (toggle) | Merged into direction 2; the proposed synthetic probe already ran. |
| Reprice the duty gap, +90 (toggle) | Premise false; residue is direction 3. |
| Attack/release asymmetry, pauses (toggle, hetero) | Short runs gain 0.7-1.5%, not 5%; dips cost about 3x their duration. |
| Encoding capped near +0.35% (toggle) | Accepted as a closure, with the ceiling corrected to about +0.67%. |
| Pin the card at the cap, joule audit (governor) | First bundle is about 10% faster per grid, not slower; fitted intercept is negative; full warm-up gave +0.019% and +2 C. |
| Elasticity sweep, duty-first policy (governor) | Rests on an 89% duty that is really 97-99%; calibration residue is direction 4. |
| Fixed-clock joule microscope (governor) | Already exists and is in use; calibration residue is direction 4. |
| 4 x K128 ring with non-blocking loads, +45 (timeline) | Ledger kill case met; K128 rings lost 1.3% and 7.5% [measured: README:286]. |
| Per-grid phase alternation, +25 (timeline) | Phases differ by about 0.5% in clock; 660 pass changes per trial; small K lost up to 19 TOPS. |
| De-phase clusters, +26 (timeline) | Clock ratio is the same at 1 SM; the ranked desync run lost 6.913 TOPS. |
| Recover idle tensor cycles, CPU burst at edges (hetero) | Edges are a few ms; CPU budget already at 1.96 of 2.0 cores. |
| dp4a beside the tensor cores (hetero) | No registers or shared memory left; below break-even in TOPS per watt. Energy never measured. |
| Recover 32 W, landing controller, init cooling (accountant) | Merged into direction 2; pre-READY cooling was closed by the organisers. |
| Cycle ledger and trial-long persistent kernel, +70 (accountant) | Ledger already closes on the node; inter-kernel gaps total 0.021%. |
| Independent accumulator streams, +140 (wild) | wgmma costs 128.0 cycles by clock64; split n128 lost 4.4% throughput and drew +31.7 W. |
| Four stages, split release, cp.async X, +90 (wild) | Idle is 0.8% and 2.9%, not 5% or more; residue is direction 3. |
| Identify the governor, +50 (wild) | Merged into directions 2 and 4. |

## 6. Completeness critique

**Directions nobody covered**

1. **Data-movement energy.** The memory lens returned nothing, yet W and X delivery plus HBM traffic is the largest measured loss. No proposal addressed energy per byte moved, as opposed to bytes moved.
2. **Energy per MAC as a function of instruction form.** Only sparse wgmma and n128 were measured. SS against RS operand sourcing in the main loop, `mma.sync` int8, and the energy of the tensor core's own shared-memory operand reads (the +31.7 W for doubled A reads suggests it is large) were not examined.
3. **Decoding the 1500 report.** Step 0a costs nothing and discriminates the three possible method classes. No lens asked what a 1500 run's telemetry would have to look like.
4. **Evaluation method on the ranked host.** The best commit was never resubmitted as an A/A control, and the last three node-positive changes scored lower live. With live noise unknown, sub-0.5% work cannot be resolved at all.
5. **CPU contribution on the ranked host.** The docs estimate 8-13 TOPS for two AMX cores [estimate: RESEARCH.md §5.1]; the node's VNNI path adds 0.2 to 5 TOPS [measured: README Rounds 60, 63]. Nobody read how many units the CPU completes on the ranked host. The ceiling is under 1%, but it is not charged to the 400 W budget.
6. **Thermal trajectory inside the timed window.** Start temperature is worth about 0.9% per 12 C on the node. Only the closed pre-READY sleep was discussed.
7. **Hybrid exact schemes.** Two residue channels plus an approximate channel were costed only in a digest (about 1.8x [estimate: `map_docs.md`]); no lens derived it.

**Claims nobody verified**

1. That 1500 was reached on the ranked h100-nvl track with the official protocol. The leaderboard leader is 1,305.9.
2. That the ranked host's steady power is about 394 W and its tensor-mode clock ratio is 0.905-0.912. Both are node measurements on a different driver.
3. That `power.draw` is a 1 s trailing average, and that the idle clock reads 1,785 MHz. Both were assumed in the artefact models.
4. That the ranked host takes the split-pipeline path. The uGPU discovery falls back to the sequential path on an unexpected GPC layout, and ranked stderr is dropped.
5. The bare-loop ceiling under ranked-protocol conditions (cool start, 7 s). Only the soaked figure exists.
6. The W-delivery share at HEAD. The ladder predates 4x4 clusters and the pipeline.
7. dp4a energy per MAC, and whether integer dot product issues at full rate on Hopper.
8. The U8xU8 result on the NVL; it was measured only on SXM.
9. The fallback rate for the two-modulus lattice with P = 61,495. Reviewers quote 3.8%, 29%, 36.35% and 100%. All are fatal, but they are four different definitions.
10. Many "dead" verdicts from before Round 63 on the node were taken at an uncontrolled L2 placement that can fake plus or minus 4-6 TOPS, and most rest on two pairs.

**Fact-sheet corrections for the next swarm.** Hidden layers at HEAD are S8xS8, not S8xU8 [verified: `tpow_solver.cu:545-547`]. N-adjacent row ordering is shipped, not open. The pairs-identical probe gave +9.8% at the cap on the bare loop, not +6% [measured: PP §9.1]. The frontier is limited by energy per op at a pinned 394 W, not by idle time or unused watts. A fresh swarm should start from these and from the 1,480-1,491 bare ceiling.
