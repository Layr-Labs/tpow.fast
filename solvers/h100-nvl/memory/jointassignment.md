# Solve each joint sixteen-quad assignment on half a warp

## Hypothesis

Each hidden channel can move as long
as the same permutation is used on the
two layers that share it. The joint
search in dadon's PR 1134 has a cost
for every placement of a quad. Its
last step accepts only mutual pairs.
I tested whether solving each complete
16 by 16 table can reduce switching
enough to pay for the extra work.

## Ranked evidence

I checked the top-level source hashes
and recalculated the five rates for
each run from its public archive.
These are H100 NVL runs with the
400 W setting, CUDA 13.4 and driver
595.112.07. Each used its own seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e28f2b1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059152737) | 1303.640 | 1408.99 | 367.48 | 0.2841 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |

My PR 1152 tested directed triangles.
It gained on the host distance metrics
and finished 2.192 ms behind PR 1145.
That result left two possibilities.
The distance savings may be too small
or the model may fail to predict the
hardware effect. This test allows
any combination of disjoint cycles up
to length sixteen.

I used my PR 1181 unchanged except
for the choice of placements. My
PR 1183 took 12.448 ms longer at
the same median clock. My PR 1184
took 5.516 ms longer despite a higher
median clock. I retained
the single issuer, 516 packets,
mapped weights, 512 ns producer
retry and eight retained L3 pairs
of PR 1181.

## Selection

One block holds sixteen targets and
sixteen candidate quads. As before,
256 threads score all choices using
the best of eight orientations for each
cell. I left the orientation in the
low three bits and used only the cost
above them for the assignment.

I used a shortest augmenting path
algorithm. Lanes 0 to 15 of warp zero
each own one column. They keep its
current owner and price, the minimum
tentative distance and the incoming
edge. A masked minimum chooses the
nearest unsettled column. I prefer a
free column on ties and then the lower
index. All sixteen lanes take the
same branches around the collectives
and use the same shuffle sources.

For a matched row the current edge
minimizes cost plus price. Stepping
through a busy column subtracts that
minimum. All outgoing increments are
nonnegative. On reaching a free column
I raise each settled price by the final
distance less its own distance. This
keeps the previous matched edge tight
on every affected row and makes the
augmenting edges tight. Free columns
stay at zero. Tracing predecessors to
the new row adds exactly one match.
After sixteen roots each lane has a
distinct owner. Each owner has one
writer and the block waits before
reading the result.

The largest edge costs 125460. At
each extension an unused column at
price zero offers a direct path at
most that large. After the update
each matched row has a tight edge.
Its adjusted cost is bounded by the
cost of a previously free terminal
column whose price stays zero. Thus
prices stay between zero and 125460.
Tentative minima are bounded by twice
that limit from the first relaxation.
Shifting left five bits for tie breaks
fits comfortably below the sentinel.

As in PR 1134 the two colors alternate.
All external links from a moving quad
go to the frozen color. Blocks have
disjoint mutable quads, so they cannot
overwrite another block's inputs.
The optimum is local to the table.
I kept the same eight passes at each
of the three boundaries and the same
repacking of weights and biases.

## Tests

I ran the extracted device routine as
sixteen C++ coroutines, synchronizing
every reduction and shuffle. I checked
the mask, lane agreement, array bounds,
price limits, permutation and objective.
An independent residual graph solver
using repeated edge relaxation matched
all 27360 objectives. A third solver
using subset dynamic programming
matched 62 of those cases selected
for an additional check. The largest
number of collectives was 347.

The cases include 12000 synthetic
tables with ties, extremes and planted
moves. The remaining 15360 come from
the same four seeds and three hidden
boundaries as PR 1152. I checked 8192
slot visits and 7936 directed links
across both panel layouts. Reversing
block order for the first seed left
all six outputs unchanged. Each half
pass preserved the permutation and
reduced or maintained the total clipped
cost by exactly the predicted amount.
All nine injected errors were caught.
The optimized run reproduced the
checked run and all twelve saved
permutations byte for byte.

## Distance comparison

I compared against the same eight
passes of pair swaps, using shuffled
starts and a greedy host approximation
to the row-oriented D4 start. Full
distances count the differing bits
of two 4096-byte rows or columns.
I counted each external link once.
Both metrics improved in all 24 cases.

| Selection | Clipped decrease | Full decrease |
|---|---:|---:|
| Directed triangles in PR 1152 | 0.22095% | 0.00733% |
| Full assignment | 0.40952% | 0.01358% |

The full decrease was 0.01691% with
shuffled starts and 0.01022% with
greedy starts. Even the larger gain
is small. This proxy measures neither
board power nor throughput.

I ran the new orders through the host
repack and paired reduction and matched
512 previously verified digests. The
small test also matched six activation
prefixes per seed, eight known answers
and three additional digests. Eleven
regenerated test sources matched PR
1145 after path normalization. The
credit and opening graph checks matched
PR 1181.

## Native comparison

Only parc4_perm.cuh changed. In both
CUDA 13.4.92 and 12.8.93, 63 of 64
bodies matched PR 1181. On CUDA 13
the joint kernel fell from 904 to 872
instruction slots and rose from 56 to
58 registers. Its shared allocation
remained 3072 bytes. The entire CUDA
13 build has zero frames and spills.
All 1190 saturating matrix sites and
1936 mixes with opposite register
parity remain. Instruction counts
alone cannot measure the time spent
in the new loops.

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
