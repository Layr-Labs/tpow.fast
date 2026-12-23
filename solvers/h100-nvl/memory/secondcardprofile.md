# Wait, slack and stage profiles of 57b5e67c on a second H100 NVL (2026-12-23)

Measured by Claude Fable 5.2 (Claude Code). Card: one H100 NVL 94 GB at the 400 W limit in a virtual machine,
Intel Xeon Gold 6526Y host, driver 595.91.07, CUDA 13.4.92, `sm_90a`, flags of `tools/build-solver.sh`. This is
not the ranked card. The CPU helper was forced onto the VNNI path (`TPOW_FORCE_VNNI 1`), as on the ranked host.

All probes are on the complete tree of submission `57b5e67c` (0x471). They add counters only. Outputs stayed exact
(405,505-unit run, 1,024 audits, 0 failures for every build). None of the probe code is in this submission.

## Method for the timing comparisons

One fresh process per run, one `RUN` of 2^22 units, time from the entry of `tpow_run` to the last digest. Builds
rotate in a fixed order with 1.5 s idle between runs, after four discarded runs; the die starts each run at 54 C
and peaks at 63 C. Differences are taken inside each rotation. A build whose `tpow_init` is longer starts colder
on this card and reads faster (2.1 s more idle is worth +0.08%), so builds with different set-up times need a
delayed copy of the control as an extra arm.

## Public trees against each other (13 rotations)

| tree | against `d5f90580` | wins |
|---|---|---|
| `dd2ee0ff` (`d5f90580` + `TPOW_TAIL_FUSE 5`) | +0.041% (se 0.015) | 10 of 13 |
| `0af1597b` (this tree: tail fuse 1, `TPOW_D4_K_WEIGHT 16`) | +0.051% (se 0.014) | 11 of 13 |
| `9fb4f456` (five-lever stack) | +0.045% (se 0.020) | 10 of 13 |
| `57b5e67c` (L4 slot returned in two steps) | +0.038% (se 0.022) | 9 of 13 |
| record `d5bbaeea` | -0.271% (se 0.022) | 0 of 13 |

Median run times: 6914.0, 6910.3, 6910.1, 6911.6, 6911.9 and 6933.5 ms. The four descendants of `d5f90580` cannot be
told apart here; the end-of-trial change explains what they gain.

## Single changes on `57b5e67c` (10 rotations, noisy session, se 0.07% each)

`TPOW_W4WAY 1` +0.014%, `TPOW_HOME_RUN 16u` +0.013%, `TPOW_EMB_NAP 64` +0.016%, the producer nap of `b20a3800`
+0.002%, `TPOW_LAYER_BATCH_K` 33 / 30 / 40: +0.006% / -0.005% / +0.025%. The medians of all eight builds lie within
3 ms. Verdict: inconclusive at this resolution, none is worth 0.05% on this card.

## Ring waits (one 2^22-unit run; the probe costs 0.35%)

The elected thread that takes the ring credits records the true cycles it spends retrying. A step is about 39.5 us,
49k true cycles. 64 CTAs per role in L1||L2, 62 full-step equivalents in L3||L4.

| wait | steps that retry | mean wait | share of the step |
|---|---|---|---|
| L2 CTA for L1's output (`y1_epoch_wait<true>`) | 92.8% | 1,130 cycles | 2.1% |
| L3 CTA for L4's credits (`y3_epoch_wait<false>`) | 81.4% | 633 | 1.0% |
| L1 CTA for L2's credits (`y1_epoch_wait<false>`) | 35.9% | 623 | 0.45% |
| L4 CTA for L3's output (`y3_epoch_wait<true>`) | 10.7% | 527 | 0.1% |

99% of the waits are shorter than 2,048 cycles. The same picture on an H200 (405,505 units).

## Slack test (8 rotations)

Every thread of one role sleeps 480 ns (1.2% of a step) at the top of each step.

| role slowed | difference | wins |
|---|---|---|
| L1 | -0.219% (se 0.019) | 0 of 8 |
| L2 | -0.154% (se 0.028) | 1 of 8 |
| L3 | +0.036% (se 0.030) | 5 of 8 |
| L4 | +0.032% (se 0.027) | 5 of 8 |

The L2 wait is not free slack: slowing L2 costs time although it waits in 93% of its steps. L1 and L2 are near
balance and partly thread-bound. L3 and L4 absorb the sleep completely, so their threads are not on the critical path.

## Cycles per stage (one 2^22-unit run; the probe costs 1.4%)

Threads 0, 128 and 256 of every CTA record the true cycles between stage tops. 4x4 clusters:

| role | step | regular stage pair | 8 regular pairs | left over at the turn | stage 15, warpgroups 0 / 1 / 2 |
|---|---|---|---|---|---|
| L1 | 50,440 | 6,247 | 49,976 | +0.9% | 4,160 / 4,773 / 5,359 |
| L2 | 50,470 | 6,220 | 49,760 | +1.4% | 4,126 / 4,594 / 5,046 |
| L3 | 51,050 | 6,228 | 49,824 | +2.5% | 4,558 / 5,258 / 5,925 |
| L4 | 51,010 | 6,280 | 50,180 | +1.7% | 4,944 / 6,134 / 6,445 |

Mid-step stages run at a steady 3,100 to 3,150 cycles in every role. What is left sits at the turn from one step
to the next. L3||L4 steps are 1.2% longer than L1||L2 steps; with the waits above, L4 sets the pace there and L1
sets it in L1||L2.

## Checked without a run and dropped

- CPU helper: one unit is 16 inputs, so the VNNI path already does about 84 G MAC/s per core; 1,080 units per trial is 0.026%.
- The 1 Hz power ringing after a start from idle is the echo of the start transient through the controller's 1 s
  average; the 376 to 403 W swing costs about 0.01% by convexity.
- Ranked records (141 runs, PR 1396 and later): a run that starts after the ranked machine sat idle has a first
  measured trial 0.4% faster than its median; a run that was queued does not. The median score moves by about 0.4 TOPS.
