# Run mixed bundles on the mapped four-layer solver in 48-unit visits

## Hypothesis

A short last grid can force an extra
embedding pass and four separate layer
launches. I tested whether keeping these
rows in the main schedule improves the
mapped four-layer solver of PR 1136.
The old short grid is still useful for
small jobs and for recovery.

## Comparison

I verified the ten top-level file hashes
and recalculated the medians below from
the public run archives. These are H100
NVL measurements at 400 W with CUDA 13.4
and driver 595.112.07. Each run used
separate seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [4c0b78fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51015302138) | 1303.546 | 1413.65 | 366.59 | 0.3760 |
| [634de602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51045659575) | 1303.594 | 1411.22 | 367.62 | 0.1151 |
| [b0147533](https://github.com/Layr-Labs/tpow.fast/actions/runs/51047002475) | 1302.631 | 1406.35 | 367.74 | 0.2315 |
| [ba36dfce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048329767) | 1303.873 | 1409.39 | 367.18 | 0.2446 |
| [7ca92863](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048998673) | 1303.266 | 1409.59 | 367.20 | 0.1633 |
| [969afb6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51050922116) | 1300.267 | 1403.31 | 368.57 | 0.0847 |
| [f52533e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51052223273) | 1295.746 | 1416.49 | 368.68 | 0.3166 |

I started from [dumbjack PR 1136](https://github.com/Layr-Labs/tpow.fast/pull/1136).
It combines the four mapped layers of
[dadon PR 1134](https://github.com/Layr-Labs/tpow.fast/pull/1134)
with the delayed projection resets from
PR 1132. PR 1137 beat PR 1134 when it
disabled 2D input transfers. PR 1140
made the equivalent change to PR 1136
and lost speed. I kept the original 2D
and 5D transfers, the ten and twelve
bands from PR 1095, the paired output
derived from my PR 1084 and the PR 1136
CPU path. I also kept its projection.
PR 1142 tried a streamed projection
and a higher CPU target together.

## Schedule

I adapted my [PR 1096](mixedvisitsresult.md)
to this base. I used the 48-unit visit
size of dadon's PR 1090. T is the number
of visits rounded up. The full bundle
here uses 516 packets of four rows
on the narrow closing pair. To preserve
that split I set P to floor(43T/1430).
Each regular block takes T-P visits and
each supplemental block takes 32P visits.
The total is 4(T-P)+32P/8 = 4T rows.

At 17160 visits the regular count is
16644 and the supplemental count is
16512. At one grid they are 257 and 224.
I kept the conventional path below 34
visits. The regular and narrow groups
use the same input pages with contiguous
row numbers. The former grid count
argument now holds the narrow visit count
in the closing pair. I updated both
captured lengths and the direct calls.

## Clearing and replay

A retry may switch from the online
layout to the standalone layout.
I sized the clear for the larger of
48T and the previous padded extent.
The next bundle can still cap how much
we clear. I used the same bound for its
maximum need, the descriptor and the
dirty prefix carried into the next call.
A cancellation clears the full array
before replay. Only valid units produce
digests.

I checked all 823680 sizes and detected
eleven errors. The new layout needed more
space in 149760 cases, less in 574080,
and the same in 99840. The worst excess
was 47 units of online work and 107
units of clearing. The host simulator
replayed 1290813 calls with 8142980
batches, 3984785 deferrals, 2987967
shortened clears and 445564 recoveries.
It checked both outstanding descriptors
and caught thirteen injected faults.

## Checks

I compared all 64 kernel bodies with
PR 1136 on both toolkits. Only the 1x2
closing kernel changed. CUDA 13.4.92
went from 160 to 161 registers and
5336 to 5320 slots. It used no stack or
spills. CUDA 12.8.93 kept 168 registers
and the existing 48-byte frame in this
kernel. Its static local loads fell
from 22 to 20 and stores from 14 to 13.
The other two nonzero frames were
unchanged. All nine other top-level
files matched PR 1136 byte for byte.

I replayed 52730816 hidden tiles,
1687386112 panel reads and all 823680
projections and deferred completions
across the whole-grid and partial cases.
This caught ten faults. I checked 163840
weight vector addresses against the repack
formula, including the split last panel.
I checked 17307648 activation half-panels
against independent page offsets. These
tests detected eleven faults.

The dependency model treats a three-credit
publication as one completed block and
the last visit as three separate group
publications. It caught thirty errors at
one grid. I checked 34, 35, 66, 67, 199,
263, 264, 265, 511, 838, 2112 and 17160
opening visits and their closing splits.

| Full bundle | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1496693200 | 3294528 |
| Closing | 844990848 | 1481557082 | 3207828 |

I tested 73101 admission cases. I checked
the paired reductions in 2000 shuffled
units against independent signed sums.
All 8192000 additions agreed and the
check detected 22 mutations. I tested
both repack grid heights and the unsplit
path with ordinary vector loads and stores.
I replayed shuffled D4 groups and all eight
orientations at 1048576 positions and
caught three errors. This checks permutation
use only. I matched
512 digests on direct and D4 layouts and
repeated both with paired sums. I also
matched eight standard cases, six activation
prefixes and three additional Rust digests.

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
