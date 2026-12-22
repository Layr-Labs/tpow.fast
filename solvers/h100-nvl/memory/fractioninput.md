# Give a quarter of the early L3 activation accesses normal L2 priority

## Hypothesis

Each 3 MiB strip of Y2 has five
sets of readers in L3. Three
square clusters, the middle
cluster and four side pairs
cover each input address. The
side pairs cover a quarter
each. If the first readers
discard a useful line, a later
reader may need another HBM
transaction.

A five percent reduction in
repeat reads of one such stream
would avoid about 2.44 GiB of
traffic per 16645-visit launch
if those requests would otherwise
miss L2. This calculation is
conditional. The archive has
no cache counters. Additional
retention can also evict weights
or live outputs.

## Controls

I read the top-level sources and
checked the five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e188a0f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51117641749) | 1294.661 | 1421.76 | 369.07 | 0.4307 |
| [cf493ff7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51119292840) | 1305.977 | 1407.77 | 367.26 | 0.1555 |
| [7c4905c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51121435294) | 1305.810 | 1410.61 | 366.56 | 0.9298 |

I chose PR 1198 as the control.
Its later mean was 1307.442.
PR 1217 reached 1313.363 in
its first trial and averaged
1303.738 over the last three.
I restored the twelve bands
of PR 1198. The earlier smaller
layout in PR 1214 lost 12.742
on the median. PR 1216 had a
smaller effect on the opening.
I kept both timings unchanged.

I revisited my earlier test
86395748 in inputpriorityresult.md.
That worker requested full normal
priority. It measured 1297.323,
between the two runs of the
unchanged control at 1297.073
and 1300.247. The earlier base
also had different weight and
output scheduling. The current
worker uses early eviction on
the regular output and the
reader. It has a different set
of lines competing for space.

I also read dadon's 6b30570c,
which tried to align all five
readers with extra progress
checks. That entry measured
1295.087. I used the reader
analysis and kept this experiment
free of additional pacing.

## Change

Only tpow_solver.cu differs.
In issue_l3 I changed the
cache policy of regular M=4
activation transfers on CUDA 13.
I used [PTX createpolicy](https://docs.nvidia.com/cuda/parallel-thread-execution/#data-movement-and-conversion-instructions-createpolicy)
with evict_normal as primary,
evict_first as secondary and
fraction 0.25. This requests a
probability on each access.
The evicted lines and the order
of service are up to the device.
The side pairs still request
early eviction on these reads.
The actual arrival order of the
reader groups is unconstrained.

There are no new prefetches,
transfers, counters or polls.
The hint is passed through
the same policy operand to
the square tensor copies and
middle bulk copies. The base,
strides, masks, descriptors,
byte counts, barriers, reuse,
quantization and stores have
their original source values.

## Address check

I extracted the row and column
functions, square masks, shared
offset and addressing expressions
and walked 16645 regular visits.
I checked the multicast peers
and compared every first byte
and span to independent 64-bit
indexing. I checked the number
of readers at 12288 byte
granularity on each visit.

| Group | Requests | Logical bytes |
|---|---:|---:|
| Square | 12783360 | 157081927680 |
| Middle | 2130560 | 52360642560 |
| Side | 2130560 | 52360642560 |

The sweep covered 52360642560
unique bytes, 21305600 half-panel
reads and seven detected faults.
The three variants gave identical
address test sources. I checked
17308160 activation half-panels
and 65536 opening weight vectors
in the separate indexing test.
The coverage, bias, credit,
walk, graph, host, dirty buffer
and D4 tests matched the control
after path normalization.

## Native inspection

Compared with PR 1198, 61 of 63
bodies match on CUDA 13.4.92.
The square and middle closing
bodies keep 3776 and 2136 slots,
168 and 155 registers. Their
instruction scheduling and
uniform register assignments
also changed. I checked the
final gate order, W5 acquisition,
projection drain and return.
All 1190 plain matrix sites and
1936 mixes at opposite parity
remain. No frames or spills.

Switching from one eighth to one
quarter changed just four bits
across the two bodies, one in
each of four uniform moves.
I also compiled a half fraction
in the square body alone. Its
two corresponding uniform moves
changed one bit each relative
to the quarter version.

On CUDA 12.8.93 all 63 bodies
match PR 1198. The opening
frame stays at 24 bytes and
the closing frame at 56.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
