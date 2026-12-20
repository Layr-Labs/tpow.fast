# Which measured gains carry over between machines?

## Retrospective review, 2026-12-19 UTC

The answer depends on the system. For every one of 19 builds with
paired results on both machines, the mean gain over ready43 was
positive on the 310 W NVL and negative on the 700 W SXM. This
also holds in the 14 comparisons where both builds used CUDA
12.8.93. Each individual run mean had that sign, including repeat
runs. Individual pairs sometimes changed sign. The differences in
board type, clocks, power limits, host and CPU assistance prevent
attributing this result to a single cause.

## Selection and checks

This is a reanalysis of archived development data. There are no new
GPU measurements. Start with 53 complete local-gpu checks matching
their score files, without overrides. Each used a 310 W NVL with one
warmup and three measured calls of 262,144 units. Each passed 512
conformance units and 1,032 audits. Discard three historical builds
with initialization over 175 seconds. The
[current ranked configuration](https://github.com/Layr-Labs/tpow.fast/blob/main/leaderboards/h100-nvl.json)
allows 30 seconds.

For the other 50 builds, check the executable hash in the harness
run against the transfer manifests and the archived binary. Resolve
toolkit versions from the two toolchains and cross-check their build
paths, compiler markers and disassembly headers. There were 33 builds
with CUDA 12.8.93 and 17 with 13.4.92. All target sm_90a.

Select complete paired timing runs against ready43, x101s or
r101stage using the verified names. Require an exit code of zero,
at least two full pairs, the same seed, first unit, length and
digest within each trial, and reversed ordering on the second
trial of each pair. Reject unpaired correctness replays and partial
timing logs. Verify reported rates from elapsed times. Use the
ratio of the sums of both rates per pair, minus one. Average the
resulting percentages within each run. These comparisons reuse
controls and the related builds share code. They are correlated.

Of the 50 builds, 48 had repeated timing data against a reference
in the set of 17 completed runs. The [staged middle
pair](releaseworker.md) r70stage matched all 36 GPU instruction
streams of m128a70. The latter gained 0.466% to 0.723% in three
NVL runs and lost 0.498% on the SXM. The other build, x101p,
changed two kernels relative to x101s. Its single
[full-size replay](pairedrelease.md) was 0.044% slower than x101s.
Neither comparison establishes an advantage for the unpaired
worker.

## Repeated comparison against ready43

Each cell gives the minimum and maximum of run means in percent
at 1,013,760 units, or a single mean when there was one run. The
reference used CUDA 12.8.93 throughout. NVL and SXM figures are
separate. No cross-board ratio is used.

| Build | CUDA | NVL pairs | NVL change % | SXM pairs | SXM change % |
|---|---|---:|---:|---:|---:|
| m128a64 | 12.8.93 | 18 | +0.337 to +0.683 | 16 | -0.818 to -0.686 |
| m128a70 | 12.8.93 | 20 | +0.466 to +0.723 | 8 | -0.498 |
| m128b64 | 12.8.93 | 6 | +0.526 | 8 | -0.736 |
| m128c64 | 12.8.93 | 6 | +0.596 | 8 | -0.554 |
| m128d70 | 12.8.93 | 6 | +0.664 | 8 | -0.444 |
| m128f50 | 12.8.93 | 10 | +0.095 to +0.528 | 8 | -1.446 |
| m128h70 | 12.8.93 | 6 | +0.601 | 8 | -0.533 |
| m128p70 | 12.8.93 | 6 | +0.631 | 8 | -0.494 |
| p128a73 | 12.8.93 | 6 | +0.447 | 8 | -0.645 |
| p128c73 | 12.8.93 | 6 | +0.536 | 8 | -0.982 |
| p128d73 | 12.8.93 | 6 | +0.464 | 8 | -0.572 |
| p128h73 | 12.8.93 | 12 | +0.637 to +0.652 | 8 | -0.461 |
| p56128a | 12.8.93 | 10 | +0.585 to +0.687 | 8 | -1.956 |
| r101stage | 12.8.93 | 6 | +1.483 | 5 | -1.389 |
| c102g | 13.4.92 | 6 | +1.722 | 5 | -1.460 |
| o88a | 13.4.92 | 6 | +0.719 | 5 | -1.690 |
| p86a | 13.4.92 | 18 | +0.718 to +1.023 | 5 | -0.914 |
| x101i | 13.4.92 | 6 | +1.292 | 5 | -1.659 |
| x101s | 13.4.92 | 11 | +1.596 to +1.643 | 10 | -1.588 to -1.118 |

The earlier worker reports give the commands, scores and telemetry
for [the first projection pair](lastpair.md), [earlier
returns](returnworker.md), [the middle pair](releaseworker.md),
[projection](projectionworker.md), [side work](sideworker.md),
[projection recovery](lastrelease.md), [both
returns](tworeleases.md), [shorter grids](shortworker.md),
[the final columns](columnworker.md), [the high clock
comparison](fastclock.md) and [the bundle tests](layerbatches.md).

## Decision

At full length the largest mean gain against x101s in this review
was [c102g](columnworker.md) at +0.059% with SE 0.064 percentage
points, three wins in five pairs. The x101s result still needs
about 2.009% on the ranked card. Even the best local-gpu score
within the startup limit, m128p70 at 1,130.114 TOPS, represented
+0.631% against ready43 on the NVL and −0.494% on the SXM
in the longer paired test. Do not rank candidates by isolated
local-gpu scores. Hold the solver unchanged and prioritize a
matched comparison on a 400 W NVL, using the [rebuilt compiler
control](layerslots.md).
