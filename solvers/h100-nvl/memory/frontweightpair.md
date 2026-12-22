# Share mapped weights only between the narrow L2 row pairs

## Hypothesis

A 192 by 128 activation panel costs
24 KiB to read. A 256 by 128 weight
panel costs 32 KiB. When two neighboring
blocks share the weights, the cost of
reading separate activations can be
lower than the cost of reading separate
weights. However, the last two stages
retain weights into the next tile and
the opening and closing have different
activation reuse. I isolated the opening
where that calculation is simpler.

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
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e2fa1894](https://github.com/Layr-Labs/tpow.fast/actions/runs/51056398064) | 1303.157 | 1411.62 | 367.38 | 0.3598 |
| [8e6fd6d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054860635) | 1303.894 | 1407.16 | 368.07 | 0.4518 |
| [cbce0019](https://github.com/Layr-Labs/tpow.fast/actions/runs/51055705796) | 1302.549 | 1406.96 | 368.04 | 0.4888 |
| [37379f4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51057102854) | 1303.225 | 1409.19 | 367.41 | 0.2648 |
| [0c875331](https://github.com/Layr-Labs/tpow.fast/actions/runs/51058478582) | 1304.162 | 1410.81 | 367.48 | 0.2002 |

My [PR 1145](mixedmappedresult.md) is
the direct control. Dadon's PR 1146
changed the opening and closing pairs
together in PR 1136. Its gain against
that parent was 0.021 TOPS. Dumbjack's
PR 1147 combined both pairs with the
mixed schedule and different CPU work.
PR 1149 remapped partial sums and used a
lower CPU target. PR 1151 used the same
layout with a higher target and the row
polling from my [PR 1148](exitacquireresult.md).
PR 1151 led PR 1145 by 0.111 TOPS across
different seeds. I kept the original waits,
partial sums, launch order and CPU target
to measure the opening change alone.

## Mapping

I compared the L1 and L2 bodies in
PR 1146 and PR 1147 and found them
identical. I used their four L2 pair
roles in the narrow opening kernel.
For role r below four and rank p,
column = 14 + floor(r/2) and
row = 2(r mod 2) + p. The two remaining
roles still run the embedding.
Each pair visits one column on two
adjacent rows. The new route runs with
both toolkits. The transfer helper loads
two panels and needs no repair case
because it only runs in L2.

Each CTA loads its own two activation
panels to disjoint offsets, as well as
one weight panel that goes to both ranks.
Rank zero issues the low panel and rank
one the high panel. The remote consumer
count remains one. Both ranks use the
same bias column and keep the original
two weight slots across a turn. Each
visit covers all eight row and column
combinations and returns two credits
per row in addition to the fourteen
from the larger clusters.

## Request model

I counted payload bytes requested at the
source before cache hits. With a fresh
weight, a pair requests 96 KiB of input
and 64 KiB of weights, down from 48 and
128 KiB respectively. When weights are
retained it costs 48 KiB extra. A repeat
visit with fourteen fresh stages saves
128 KiB per pair. The first visit saves
256 KiB. The unchanged bias cost is
included below.

| Full bundle, four pairs | Bytes |
|---|---:|
| Previous requests | 179936698368 |
| New requests | 170939392000 |
| Decrease | 8997306368 |
| Delivered to both ranks, combined | 233917390848 |

The decrease of 8.38 GiB is a source
count. The extra local activation reads
can also raise contention for one page.
Only measurement can show the net effect.

## Checks

I replayed 17160 visits and all 720
permutations of six roles with five
visits each. The model checked 2657280
stages and 5314560 panel positions.
It checked the retained 641248 weights,
physical offsets, paired coverage,
per-rank byte counts, bias reuse and
credits. It detected twelve mutations.

I remapped the logical readers in the
dependency model and exchanged the
weight and activation edges between
the two ranks. All 30 fault cases at
one grid were detected. Clean checks
covered 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.
The full opening drained 873238080 events
and 1496418656 edges with 3294528
ordered uses. I matched twelve generated
test inputs to PR 1145 after adjusting
the source extractor to the new branch.
The actual lane and page checks above
cover the changed code.

Only tpow_solver.cu changed. All but
one of 64 kernels matched PR 1145 on
both toolkits. The narrow opening kept
162 registers and no stack. CUDA 13.4.92
cut it from 8088 to 8072 slots. The
14 local 5D transfers became seven
multicasts. The seven bulk multicasts
became fourteen local bulk copies.
CUDA 12.8.93 went from 8552 to 8488
slots with six corresponding transfer
sites. Its three existing stack frames
stayed fixed and CUDA 13 had no frames.
The signed and unsigned INT8 matrix
instruction counts were unchanged.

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
