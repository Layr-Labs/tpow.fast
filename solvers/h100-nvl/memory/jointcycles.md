# Allow directed three-way exchanges in the joint row and column search

## Hypothesis

One ordering of a hidden layer sets
both the output row order and the
next layer's input column order. The
existing search swaps two four-channel
groups if both choose each other.
Three groups can sometimes improve
together even when no pair can. I
tested whether the extra search up
front can pay for itself across all
the multiplies that reuse the weights.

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
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e2fa1894](https://github.com/Layr-Labs/tpow.fast/actions/runs/51056398064) | 1303.157 | 1411.62 | 367.38 | 0.3598 |

I used [PR 1145](mixedmappedresult.md)
as the control. My [PR 1148](exitacquireresult.md)
ran 4.767 ms slower by median despite
a fast second timed trial. I kept the
original waits. The parent combines
the mixed visits from PR 1096 with
dumbjack's PR 1136. I kept the mapped
four layers and the joint distance table
from dadon's PR 1134, the delayed resets
of PR 1132 and the paired projection.

## Assignment

For each of three boundaries between
layers, the existing table has 16 target
rows and 16 candidate quads. Each entry
contains a cost and the best of eight
orientations. I left all entries unchanged.
A thread now evaluates its source as
a swap partner and as the next member
of each possible directed triangle.
I subtract the respective diagonal costs.

I only consider strict improvements.
I put the smallest index first in a
cycle without reversing its direction.
For a pair I repeat the lower index.
The three hexadecimal digits then give
an unambiguous 12-bit tie break. Each
edge cost is at most 255 times
(35+31+34+24+4(22+6+64)), or 125460.
Twice the largest possible improvement
on three edges is 752760. Subtracting
that positive amount from 1048576 gives
a priority that fits in 20 bits.
The all-ones sentinel cannot represent
an improving cycle.

A 16-lane XOR reduction with distances
8, 4, 2 and 1 chooses each destination's
best offer. Every thread participates.
After the block barrier every member
of an accepted cycle must have picked
its exact key. Overlapping cycles cannot
both pass. All other destinations keep
their own source. I use the orientation
from the chosen table cell in either case.

## Independence

I checked all 8192 group positions
over eight sweeps and both colors.
Each sweep is a permutation of all
1024 slots. I verified the opposite
color and the return edge for all 7936
directed links across the forward and
reversed panel layouts, including 1792
longer links. Each block reads its own
16 quads and neighbors of the other
color. No block writes another block's
source or a live neighbor in a half pass.

## Host comparison

I generated rows for four deterministic
seeds and transposed the following layers
to compute exact Hamming distances on
4096 bytes per row and per column. I
used the solver's clipped distances to
choose moves. I measured both clipped
and full distances with the same weights,
counting each undirected external link
once. I tested three layer boundaries,
a shuffled input and a row-oriented D4
input per seed. The latter is a greedy
host approximation to the initial order.

The table reports aggregate decreases
relative to mutual pair swaps in the
same 16 half passes. Both methods reduced
both costs in all 24 comparisons.

| Selection | Clipped decrease | Full decrease |
|---|---:|---:|
| Mean gain per moved quad | 0.19816% | 0.00658% |
| Total gain per accepted cycle | 0.22095% | 0.00733% |

I picked total gain. The improvement
in full distance is small. This metric
estimates switching activity and cannot
predict the board power or clock.

## Checks

I extracted the device helpers. I
independently enumerated each pair and
both directions of each triangle, checked
the half-warp winners and verified the
resulting permutations. The 12000 test
tables include uniform costs, extrema,
ties, and prescribed swaps and triangles.
Including the replayed distance tables
I checked 27360 assignments and 7004160
lane proposals. Reversing the block
order gave the same results for all six
cases on the first seed. At every half
pass the global change equaled the sum
of local changes and never increased
the clipped cost. The checks caught
nine injected faults. Optimized and
bounds-checked runs agreed.

I sent the new orders through the host
repack and paired reduction for each
selection rule and matched 512 digests
against independent references. I also
matched eight standard digests, six
activation prefixes and three additional
Rust digests for each rule. I regenerated
twelve host test sources and matched them
to PR 1145 after path normalization.

## Build

Only parc4_perm.cuh changed. In both
CUDA 12.8.93 and 13.4.92, 63 of 64
kernels matched PR 1145 byte for byte.
The joint exchange grew from 904 to
928 instruction slots and from 56 to
58 registers. The alternative mean
rule needed 936 slots. In both cases
the exchange kept three block barriers,
3072 bytes of shared memory and zero
stack. I saw the four butterfly shuffles
at offsets 8, 4, 2 and 1 in both builds.
The count of static shared loads fell
from 57 to 25. This count excludes loop
multiplicity. The three existing frames
in the CUDA 12 build stayed unchanged
and CUDA 13 had no stack use.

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
