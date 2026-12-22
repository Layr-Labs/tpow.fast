# Publish regular Y1 and Y3 rows immediately after storing them

## Hypothesis

A reader can start a row once every
writer has stored its portion. In
PR 1185, each producer waits until
its next visit has begun an unrelated
matrix step before notifying the
readers. On the last visit it takes
a separate path. I tested whether
publishing right after the stores
reduces time waiting in the reader.
The cost may be an earlier stall
for the warp that sends the credit.

## Measured controls

I checked the top-level sources and
recomputed all five rates from each
H100 NVL archive. The runs used the
400 W setting, driver 595.112.07
and CUDA 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [36daa293](https://github.com/Layr-Labs/tpow.fast/actions/runs/51091546534) | 1304.644 | 1409.80 | 367.48 | 0.1424 |
| [5d21aa8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51093315980) | 1301.874 | 1404.32 | 367.22 | 0.9385 |
| [f2679cdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51095512213) | 1297.481 | 1402.50 | 369.02 | 0.8506 |

I used the comparison of later
trials from 0xChqrles in PR 1191
alongside the official median.

| PR | First warmup s | Mean of trials three through five TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1191 | 6.889 | 1304.733 |
| 1192 | 6.904 | 1304.603 |
| 1193 | 6.872 | 1299.119 |
| 1194 | 6.888 | 1295.230 |

PR 1181 leads this sample by official
median. PR 1185 leads by the later
mean. I used PR 1185 directly and
dropped PR 1194's wait change. PR
1194 lost 9.533 TOPS to PR 1185.
Delaying the reader return to the
ordinary wait was a poor trade on
that run. The early reader waits
are both restored here.

## Change since PR 1185

Only tpow_solver.cu differs. In the
CUDA 13 and later paths of L1 and
regular L3 I notify readers just
after the epilogue stores. The
opening still uses warp one for
publication. The closing retains
warp eight. My PR 1165 moved Y3
publication to warp one alongside
two credit changes and trailed
PR 1160. I kept the original roles
while testing the time of release.

The reader poll and credit counts,
host scheduling, 516 full packets,
weight assignment, mapped copies
and private bias arrays are unchanged.
The supplemental writers still
publish after groups of eight.
The prefilled paths use their
original protocol.

## Ordering

Each of the three groups executes
its stores and joins the same named
block barrier. One warp waits for
the 384 arrivals. One thread in
that warp adds three to the row
counter with GPU release ordering.
The other warps can proceed as soon
as they arrive. A reader still uses
an acquire load and an async proxy
fence before requesting data.

There are sixteen regular writers
per row, so the increment remains
48. The writers still need all
sixteen returns before they reuse
a shared region. The old final
visit sent three increments of
one from each block. This version
sends the same single increment
of three as on earlier visits.
There is no send from a zero-length
loop. The prior final branch is
disabled only for these paths.

## Host verification

I extracted the new guards, sender
calls, supplemental tests, row offsets
and final branches. I checked the
warp and lane predicates in both
publication helpers. I exercised both
compiler paths over lengths 0, 1, 2,
17, 34, 264, 17159 and 17160, rounding
the supplemental cases to complete
groups of eight. I tested all lanes
through 34 visits and each warp's
lead lane for longer cases. I used
four rows and six columns through
264 visits and one row and column
at the two largest lengths.

The test covered 2492 calls, 884576
visits and 38303280 lane events.
It counted 500740 posts carrying
1338540 credits including 209755
immediate publications. It caught
18 injected faults, including wrong
row selection, double or missing
final publication and wrong warp.

In the dependency model I joined
the three output groups after step
fifteen and linked the publication
barrier to the next matrix group
of the sending warp. I used 34,
264, 265, 511, 838 and 2112 input
visits. The twelve clean schedules
totaled 406240960 nodes and 697650780
edges with no cycles or count errors.
All 36 fault cases gave the expected
cycle or count mismatch.

Eleven generated tests matched
PR 1185 after normalizing paths.
The exact assignment test matched
PR 1185 after the same normalization.
The generated bias check matched
PR 1181.

## Native inspection

CUDA 13.4.92 matched 60 of 64
bodies in PR 1185. Each changed
body has one fewer global add
site. I verified the final store,
the 384-thread barrier and the
release in order with no matrix
instruction between them.

| Kernel | Before slots | After slots | Before registers | After registers |
|---|---:|---:|---:|---:|
| Square opening | 4664 | 4640 | 164 | 164 |
| Square closing | 3888 | 3872 | 168 | 168 |
| Mid closing | 2216 | 2216 | 155 | 156 |
| Narrow closing | 5328 | 5304 | 161 | 161 |

The alternative with warp eight
on both publications matched these
counts. I kept the original warps.
There are no frames or spills and
all 1190 matrix sites keep saturation.
All 1936 mixes retain opposite parity.
CUDA 12.8.93 reproduced all 64
bodies of PR 1185 with the original
three frames totaling 128 bytes.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
