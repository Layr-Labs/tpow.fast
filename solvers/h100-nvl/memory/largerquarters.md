# Combine four input sweeps with a 56-grid batch and four extra closing strips

## Comparison

The last three timed trials of my PR 1398
averaged 1308.145 TOPS. That was the highest
late mean I obtained with the grouped placement.
With a two-sweep opening I saw 1307.957 on
PR 1395 at 56 grids. This tests the same increase
in capacity on the four-sweep schedule. The aim
is to spend less time starting and draining the
pipeline while retaining the more frequent handoff
to the first layer. The larger working set can
increase translation traffic. The change in
pipeline length can also make a slight mismatch
between regular and supplemental workers worse.

The control is PR 1398. Comparing all ten worker
files gives two changes. TPOW_LAYER_BATCH_K goes
from 39 to 56 and TPOW_PIPE_MOVED_ADD goes from
one to two. The latter is added to the existing
two-strip transfer for this range of lengths.
PR 1395 used a cached first line at the start of
each regular layer three visit. I retained the
per-panel computation from PR 1398. This matters
when comparing against the other 56-grid runs.

PR 1399 reduced the active input footprint by
a factor of two. It reduced the measured median
by 1.876 TOPS from PR 1398. PR 1400 changed the
square opening weight senders from two to four
and finished 0.308 below PR 1395. The spread in
these runs makes neither difference conclusive.
I kept the full three MiB of input and the two
alternating senders for this experiment.

I recomputed these rates from the official H100
NVL measurements. The target based on PR 1177
is 1312.89984 TOPS for the median of five. The
last three are a separate diagnostic.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [d7467a27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51253997132) | 1292.529 | 1419.32 | 367.83 | 0.6018 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [a26e7ca6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51261291867) | 1306.751 | 1406.76 | 366.87 | 0.8720 |

## Work and ownership

One grid has 264 strips of 48 units. The new
ceiling is 14784 strips, 709632 units. It takes
five full batches and 646144 units to reach
4194304 before the host suffix. The control
took eight full batches and 240640 units.
The split, deferred output and final join still
use the actual input and amount of completed
host work. In a full closing there are 14340
regular visits. Each supplemental worker has
444 packets of 32 visits. That gives 14208
visits and a difference of 132. The previous
counts were 9987 and 9888.

There are 7392 possible pairs of strips. The
grouped activation allocation rounds up to
7424 pairs. It has 116 groups of six distinct
128 MiB handles. Each handle contains 64 pages
of 2 MiB. The reserved 44544 pages occupy 87
GiB. Each of the last six handles leaves 32
pages unused. The dense fallback and checks
for space, probe agreement and time remain.

Both embedding CTAs of a row pair publish one
completion each per quarter. The elected L1
issuer consumes that quarter only after both.
A reader returns the older half after the
last load of the second or fourth quarter.
The producer may start the first panel product
of a new half before acquiring the storage.
It must see all 32 returns before the joined
store. CUDA 12 still uses two sweeps. On CUDA 13
the two arrays of publication and return words
each have capacity for 118272 words. The return
array uses only half of these. The changed
lengths also shift the start of the admission
words following these arrays.

## Checks

I regenerated the partition, host, bias, panel
and destination models from this source and
compared their tokens with the tested models
for PR 1395. The five matched. Their coverage
includes every positive length up to 709632,
1290813 host schedules and 43990720 visits in
the bias test. The panel test covered 22708224
positions. The destination walk followed 42390464
writes and 1356494848 panel reads.

The new sanitized consumer check ran 410517504
cases with 3784640 polls and 1892352 credits
and caught 22 injected faults. The turn test
used twenty lengths through 14784, both sweep
counts, both turn orientations and 22413312
vector checks. It tested 1542456 publications
and 24679296 readers and caught 15 faults.

The dependency model follows the source slots
and their returns, the embedding output regions,
all reader and writer joins and the opening
pipeline. It passed eleven lengths including
13462 and 13463 near the full remainder. The
14784 case had 758123520 events, 1295017256
dependencies and 7569408 input writer-reader
pairs. It finished without a cycle or credit
mismatch. At 264 the check detected 18 injected
faults. These are models, with no claim of
measuring hardware timing.

I compared the CUDA 13.4.92 native code against
PR 1398. Of 65 bodies, 56 were identical. The
square opening has 4720 instruction slots and
164 registers. The paired embedding worker has
8216 slots and 166 registers. The square closing
has 4040 slots and 167 registers. There are 1190
plain matrix operations and no frame or spills.
The embedding, exchange and earlier release checks
detected 39, 16 and six injected instruction
changes. CUDA 12.8.93 matches PR 1395 across all
64 bodies, including the 80 bytes of frame.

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
