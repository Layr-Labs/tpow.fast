# Longer groups of pairs, 2026-12-19 UTC

## Hypothesis before editing

The first two matched timing pairs on the 310 W NVL suggested
a possible 0.3 to 0.5% gain from [four grids](layerbatches.md).
The full comparison is still pending. If weight residency is
responsible, one more doubling could remove half the remaining
refills. Grouping by eight would lower the 64 MiB per four
grids ceiling for refilling resident weights to 8 MiB per
grid. A gain of 0.05 to 0.2% would be relevant only if
reproducible across allocations. As in the preceding experiment,
credit the public grouping suggestions from benbuschmann
(c69cf1ea-423d-42bc-94fa-9a949635e36b) and 0xChqrles
(8b4068ac-2fba-435d-b8b5-a8897484e57f).

Increase the host bundle size to eight in a copy of the exact
worker. Compare lengths one, four and eight inside the
bundle and both projection orders for lengths four and eight.
Compare to the corresponding four-grid workers to measure the
cost of more graphs and a later digest. Require equal results
on the entire range of grid and bundle boundaries and check
the CPU threshold, the higher peak memory and the range of
all 32-bit intermediates. Each extra pending H2 output uses
792 MiB. On allocation failure keep the one-slot fallback.

## Host checks

Use lg117a for single grids, b and c for groups of four and d
and e for groups of eight. Reverse the order in c and e.
The host schedule model covered 2,027,540 cases. For each of
the five schedules, choose whether the weights are pending
and whether grouping is enabled. Enumerate zero through
101,376 units inclusive. Check a unique live slot while
storing and the correct grid index on every projection. All
3,104,715 writes paired with exactly one read in 1,406,619
groups. Sequential or partial grids accounted for 6,019,125
other visits. All calls emitted the requested count.

The counters at this size cover at most 1,622,016 rows,
3,244,032 input blocks, 103,809,024 input bytes and 51,904,512
32-bit partial sums per buffer. The extra allocation for
seven activation grids uses size_t and 5,544 MiB. The largest
per-grid activation index still lies within 792 MiB.
The request and unit base use 64-bit arithmetic. Using the
existing four-bundle minimum for CPU assistance moves the
threshold from 202,752 to 405,504 units. In particular both
the 1,013,760-unit timings and the long replay still exceed it.

All five builds used CUDA 13.4.92, sm_90a and the same flags
as x101s. No stack spills or C751 warnings. All 50 functions
had the same device instruction streams as x101s. This checks
that the increase in host grouping and storage is the only
variable, including for the short-grid fallback.

Extend the [previous verification](layerbatches.md) with
boundaries at five, six, seven and 24 grids, a new CPU
threshold at 32 grids and a short final case at 405,569
units. For each boundary test one less than the boundary,
exactly the boundary and one more. Include digest comparisons in the long
replay across the new grid and
bundle boundaries by sampling completed output units.

## Device run

A 310 W H100 NVL with driver 595.112.07 and Xeon Platinum
8452Y. CUDA 13.4.92, sm_90a. The unmodified control on two
4,194,304-unit calls with the same protocol as the
[earlier worker test](layerbatches.md) reached a median
1,044.471 TOPS. That is 62.52% of nominal peak. Spread
0.318%, median 1,020 MHz and 308.65 W, maximum 48 °C,
mask 0x4, maximum 1.7426 cores. All figures in this test
are unofficial.

```
REPLAY=1 timeout -k3 333 python3 -u /workspace/scope/bounds117.py x101s pa114a pa114c pa114d lg117a lg117b lg117c lg117d lg117e
```

All nine workers passed the known-answer checks. The 69
requests across 62 seeds matched for all 11,157,925 units
(178,526,800 output bytes) per worker. Eleven ended at the
domain limit. Maximum CPU use on the long replay was 1.7439
cores. The independent Rust check agreed on all 297 distinct
sampled units from 46 seeds.

## Matched trials

Use the same whole-request comparison, cyclic rotation and reverse
order, telemetry and SE definitions as in the
[earlier comparison](layerbatches.md). Six pairs each.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py x101s pa114a pa114c pa114d lg117a lg117b lg117c lg117d lg117e
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q117time | x101s | 12 | 1066.992 | 63.87 | 1.661 | 1083.75 | 307.73 | 61 | 0x4 | 1.6050 | +0.000 | 0.000 | 0/6 |
| q117time | pa114a | 12 | 1063.073 | 63.64 | 1.013 | 1083.75 | 307.81 | 60 | 0x4 | 1.6014 | -0.316 | 0.179 | 1/6 |
| q117time | pa114c | 12 | 1064.716 | 63.74 | 1.293 | 1080.00 | 307.85 | 60 | 0x4 | 1.6090 | -0.199 | 0.174 | 1/6 |
| q117time | pa114d | 12 | 1066.070 | 63.82 | 1.682 | 1087.50 | 307.93 | 60 | 0x4 | 1.6041 | -0.148 | 0.203 | 1/6 |
| q117time | lg117a | 12 | 1065.980 | 63.81 | 1.499 | 1080.00 | 307.91 | 60 | 0x4 | 1.4244 | -0.154 | 0.251 | 1/6 |
| q117time | lg117b | 12 | 1062.371 | 63.60 | 1.387 | 1087.50 | 307.77 | 61 | 0x4 | 1.4341 | -0.464 | 0.219 | 1/6 |
| q117time | lg117c | 12 | 1062.470 | 63.60 | 0.437 | 1083.75 | 307.88 | 60 | 0x4 | 1.4246 | -0.341 | 0.152 | 1/6 |
| q117time | lg117d | 12 | 1061.999 | 63.57 | 0.689 | 1080.00 | 307.71 | 60 | 0x4 | 1.4228 | -0.396 | 0.172 | 1/6 |
| q117time | lg117e | 12 | 1063.290 | 63.65 | 0.628 | 1087.50 | 307.73 | 60 | 0x4 | 1.4279 | -0.338 | 0.175 | 1/6 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q117time | pa114c | pa114a | +0.117 | 0.111 | 4/6 | -0.251 | +0.464 |
| q117time | pa114d | pa114a | +0.168 | 0.120 | 4/6 | -0.289 | +0.496 |
| q117time | lg117b | pa114c | -0.265 | 0.156 | 1/6 | -0.829 | +0.295 |
| q117time | lg117c | pa114d | -0.192 | 0.096 | 1/6 | -0.412 | +0.242 |
| q117time | lg117b | lg117a | -0.309 | 0.214 | 1/6 | -1.020 | +0.542 |
| q117time | lg117c | lg117a | -0.185 | 0.201 | 1/6 | -0.558 | +0.796 |
| q117time | lg117d | lg117a | -0.241 | 0.191 | 1/6 | -0.609 | +0.666 |
| q117time | lg117e | lg117a | -0.182 | 0.185 | 1/6 | -0.564 | +0.688 |
| q117time | lg117d | lg117b | +0.069 | 0.088 | 4/6 | -0.171 | +0.454 |
| q117time | lg117e | lg117c | +0.003 | 0.052 | 3/6 | -0.181 | +0.130 |
| q117time | lg117e | lg117d | +0.059 | 0.033 | 5/6 | -0.073 | +0.163 |

## Decision

Every challenger lost five of the six matched comparisons with x101s. Mean
changes ranged from −0.464% to −0.148%. Doubling group size from four to
eight in the larger bundle made little difference. Changing the CPU
assistance threshold did reduce measured core consumption but did not make
up the time. Revert all five and retain x101s. The next profile did not
return before the machine went offline. The timings apply to the programs
as launched. We cannot confirm whether each grouped graph was selected
during timing.

A separate CPU check compiled the actual run_grids bodies with recording
stubs, the original schedule header, both buffers and all request sizes
from zero through the maximum bundle. Exercise combinations of pending
weights, graph support, cluster and feed availability, plus grouped
allocation and fallback. Require every projection to read the right live
activation, every grid to finish once, in-bounds tail coverage, and the
expected forward or reversed projection order. Across lg117a to e,
19,464,384 cases passed with 29,805,264 simulated graph launches and
57,783,600 direct calls. There were 19,462,656 partial grids. The same
test also passed for x101s and pa114a through d. This tests dispatch logic
only.
