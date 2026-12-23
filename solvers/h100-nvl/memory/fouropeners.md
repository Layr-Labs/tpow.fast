# Give each of four rows one opening weight transfer on the 56-grid schedule

## Experiment

My PR 1395 scored 1307.059 TOPS, with a spread
of 0.2170 percent and final three rates averaging
1307.957. It uses 56 grids, four additional strips
on regular closing workers, and a 128 MiB pitch
on the six middle activation planes. I am testing
the other opening transfer schedule in the code
of 0xChqrles PR 1380. I kept its large handles
in PR 1392 but left the square weight issuers in
pairs there. The experiment here changes that
single choice on PR 1395. It keeps two embedding
sweeps and the original embedding gate, to separate
the weight distribution from my recent experiments
on the activation delivery schedule.

PR 1380, PR 1384 and PR 1388 all used the same
ten worker files and scored 1307.361, 1306.720
and 1306.567 with 39 grids. Among other differences
that family uses a different last weight transfer
and projection release. PR 1391 added the four-slot
projection and cyclic side reads to that schedule
at 1306.394. My PR 1306 had tested a different
way to break up a 32 KiB request. There the same
two ranks each issued two smaller requests. That
tested the transfer size but left both halves
dependent on the same pair of issuers. Its median
was 1304.768. I retained neither that loop nor
its change to the middle shape here.

## Four participants

On a square in L1 or L2 each stage consumes two
panels. For each panel the cluster loads 24 KiB
of activations per row and 32 KiB of weights per
column. Each of four ranks in a row still issues
one 12 KiB activation request. In PR 1395 two
ranks out of four in a column each issued a
32 KiB weight request when a new pair of weights
was needed. That gave each of the two active
ranks 44 KiB of requests, with 12 KiB on each
of the other two. Now all four issue one 16 KiB
weight request, giving each 28 KiB. Total traffic
and the reused weights at the turn are unchanged.

The cost is more arrivals and more requests.
The original schedule alternates the two weight
issuers by the parity of the physical slot. Every
rank supplies weights on both slots in this test.
For each slot, the returns have to cover three
other ranks in the row, three other ranks in the
column and the issuing rank itself. The full row
and column intersect at the issuing rank. The seven lanes
of the existing return mapping give these seven
unique ranks. The first warp of each of the three
warpgroups joins on its existing 96-thread gate
before the elected senders can return the slot.
The expected count at every square rank is seven,
including reuse steps. The number of bytes at
the ready barrier still reflects whether the
weights are already there.

The 4 by 2 and 1 by 2 shapes use the old requests.
The prefilled paths use their original bulk loads.
The closing has the same 2 KiB rows for full W3
and W4 requests, the three upper senders at step
fifteen, the same staggered release and the same
projection exchange. CUDA 12 uses the PR 1395
schedule throughout.

## Address check

I adapted the transfer code in PR 1380 through
the existing compile-time option and retained
the original packing. The low row bit selects
the 128-channel panel. The next bit of the row
selects the first or second 16 KiB. For the
routed square the fifth tensor coordinate is

    4 * panel + 2 * (column / 8) + row / 2

with integer division and the column in the
range zero through fifteen. The tile shape
is 128 by 32 by 2 by 2 by 1. The second half
uses a one-unit increment of the fifth coordinate
in global memory and a 16384 byte increment in
shared memory. The 4 KiB choice of the home
half remains in the second coordinate. The
full-depth descriptor remains available for
the middle shape and for the original build.

A C++ test with address and undefined behavior
sanitizers used the actual packing formula and
the coordinate operands extracted from the four
row request. I compared 12582912 vectors over
six choices of the page phases. Each run covered
the complete two matrices, with a distinct slot
per 4 KiB block across both roles. I compared
49152 block coordinates and the coverage of all
12288 half transfers. The model also followed
the sixteen column positions, the four senders
and the two weight slots over 14784 visits. It
issued 13246592 requests and retained the prior
contents on 1892224 occasions. I detected all
sixteen mutations of row, column, phase, panel,
address, half, stage and reuse.

## Dependency and compiler checks

I checked the seven destinations for every rank
on both slots. I ran the opening dependency graph
at eleven lengths from 34 to 14784, including
13462 and 13463 for partial bundles. The full
graph covered 756112896 nodes and 1363023664
edges. No cycle or count mismatch occurred.
Twenty negative tests at 264 turns were detected,
including reversing edges from the extra weight
readers on the first and second slot of each
layer. The projection gate and exchange tests
also caught six and sixteen instruction faults
respectively.

In the local CUDA 13.4.92 build, 64 of 65 native
device bodies matched PR 1395. The changed square
opening dropped from 4688 to 4576 instruction
slots and rose from 164 to 165 registers. I
counted 22 static 5D multicast sites and 22
static 2D multicast sites in both kernels.
Dynamic work differs by rank. All four empty
barriers use a count of seven. The two ready
barriers retain their count of one.
I checked the two predicates for lanes zero
through six and all thirty predicated returns
against the corresponding joins. The check
caught 116 single-instruction mutations across
setup, predicates, copies, joins and arrivals.
There were 1190 plain INT8 matrix instructions
in the worker, no frame and no spill. The
CUDA 12.8.93 build matched all 64 PR 1395
bodies and retained its 80-byte frame.

## Reference runs

The H100 NVL measurements are from the public
benchmark archives. Yukon ranks by the median
of five timed trials. From PR 1177 the minimum
improvement of 50 basis points sets a target
of 1312.89984 TOPS.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [03d17f05](https://github.com/Layr-Labs/tpow.fast/actions/runs/51192492387) | 1304.768 | 1407.77 | 366.79 | 0.3249 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |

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
