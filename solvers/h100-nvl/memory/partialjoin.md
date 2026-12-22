# Join all projection writes before returning the next activation credit

## Hypothesis

A short buffer can keep the partial
sums of regular strips in cache until
they have been reduced to one quarter
of their size. I combined the buffer
from 0xChqrles with my earlier release
at barrier ten. I also made the
transfer of ownership explicit
between all twelve writing warps
and the warp returning a credit.

## Controls

These are ranked H100 NVL runs with
CUDA 13.4, driver 595.112.07 and the
400 W setting. I compared the code
and recalculated all five rates.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [ea5a52d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51148490561) | 1305.839 | 1408.78 | 366.86 | 0.1813 |
| [d61e7b95](https://github.com/Layr-Labs/tpow.fast/actions/runs/51149982594) | 1304.193 | 1409.59 | 367.39 | 0.2892 |

PR 1247 added early conversion to
PR 1195. The official delta was
minus 0.721 TOPS. Its author measured
a gain of 0.72 on a separate H100
NVL, along with a conflicting run
on another setup. The evidence is
mixed. PR 1198 averaged 1307.442
over its final three rated trials
and PR 1247 averaged 1306.109.
I kept the latter's storage layout
and used the former's release before
the W5 request. I restored the single
reset address after PR 1249 lost
3.210 against PR 1198 at the same
median clock.

## Ordering

Each regular L4 block has twelve
warps writing global sums. The
ordinary two stage gates each
involve one warp per warpgroup.
I wanted all contributing threads
to participate in the ordering of
these global stores without waiting
at the end of the projection.

For every strip s with a successor,
warps one through eleven arrive
at barrier five after all eight
paired reductions. In the next
visit, warp zero waits on the
same barrier at stage ten just
before the Y3 reader credit.
That is 352 arrivals and 32
waiting threads. The operation
uses the CTA barrier ordering in
the [PTX memory model](https://docs.nvidia.com/cuda/parallel-thread-execution/#memory-synchronization).

Only square L4 blocks participate.
The L3 use of barrier five is in
different blocks. Every L4 regular
block follows the same schedule
for all its visits. Visit zero
skips the wait and the last visit
skips the arrival. No part of the
new wait depends on the issue of
a later stage. Every transition
crosses the credit before the
next set of arrivals.

L3 acquires all sixteen credits
for s+1 at stage fourteen of s+2.
That completion contributes to
the stage fifteen barrier for
all three groups. The middle
group can read the words at
stage one of s+3 and convert and
clear them at stage three. Its
clear precedes the publication
of Y3 for s+3. Before L4 can
use the same slot for s+4 it must
acquire the next published Y3,
which also follows that clear.

The last three regular strips
remain in their slots. Supplemental
rows retain their ordinary positions.
I checked the packed and raw paths
in the deferred and graph readers.
I initialized the three unused
members of each vector on the
deferred scalar path. On CUDA 12
I disabled early conversion and
kept the original clearing policy.

## Checks

I replayed the launch bounds for
all 823680 lengths. The first
1584 lengths follow the standalone
case when no side packet is ready.
I checked every width of the clear
kernel through 515 supplemental
packets, covering 103626240 lines.
The packet walk tracked 52730816
projection tiles. A separate bias
replay checked 3263082496 words
with seven preloaded pairs in the
regular square third layer.

A replay of the actual slot indices,
load offsets and conversion expression
checked 430731264 paired positions,
215181312 early conversions and
221989248 graph reads. It also checked
105431040 deferred words. I included
partial grids, the leading grid,
the five-grid remainder, a bundle
one unit short of full and a full bundle. All
fourteen injected errors were caught.

I added the handoff to the closing
dependency graph for 34, 37, 263,
264, 265, 528, 1056, 2112 and
17160 visits. At full size the
model has 846106880 nodes and
1487961882 dependencies, with
1864032 checks of the handoff.
All sizes completed with no cycle
or mismatch. The nineteen negative
cases at 264 each produced a cycle
or a credit mismatch. This model
checks ordering and progress. It
does not measure device performance.

## Native code

I compared three placements of
the load and convert stages and
kept the pair at one and three.
The eight-pair preload control
spilled four bytes each way. Each
seven-pair build used 168 registers
in the square closing kernel.
The explicit arrival and wait add
eight static instructions there.
I checked both operations against
the eight reductions and the
release in the disassembly.

On CUDA 13.4.92 there are 64
bodies including the new clear
kernel, 1190 plain matrix
instructions and no spills or
frames. The original 1936 mixes
still have opposite source parity.
The four additional conversion
mixes have equal parity. On CUDA
12.8.93 there are 63 bodies and
the two pre-existing 24 and 56
byte frames.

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
