# Give the projection a larger share of the last two products

## What I kept

My direct source is [f5f1307a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50686241596),
which measured 1285.921 TOPS. The official mark on
H100 NVL at 400 W remained 1285.687 TOPS under the
50 basis point rule. The two input pairs still reuse
the L1 output release at step zero. I retained the
entry check, complete replay and saturating integer
instructions in [6da32bca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50685674014).
Both started from the ten sources in
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755).
See livefirstresult.md and pairadmissionresult.md for
the intermediate comparisons and earlier credits.

In particular the solver retains the paired execution
and projection in 3d0960da and be2274ea by 0xChqrles,
the four input blocks informed by d82e7c4b, and the
publication ideas of akki-rock05 in 51489070 and
4fba543c. It also retains the previous input
and weight packing, activation layout for the inputs,
slot barriers, host suffix and ordered output.

## Why change the work split

In the earlier instrumented cp96l experiment in
[shortcycles.md](shortcycles.md), the four blocks
on the private strip spent about 50661 cycles per
visit on the first pass and 51879 on the second.
That was a different solver and launch geometry.
It motivates an experiment on the current split.
When all 66 projection blocks have more work per
visit than the 66 preceding blocks, the projection
can hold up both halves through the two page ring.

This version assigns one of the two supplemental
pairs both passes on the same strips. The other
pair only projects. The two remaining sets of 64
regular blocks handle unequal numbers of visits.
For a bundle of eight full grids, a regular writer
has 2081 visits and a regular reader has 2019.
They previously both had 2049. The private pair
has 992 per layer. The other pair has 1984 visits.
This gives the projection about the capacity of
67 blocks on average if the supplemental passes
have similar costs.

That estimate can be wrong. The private pair reads
from a larger buffer. Regular writers do extra
integer work on row and page selection. The startup
delay before the first normal projection also grows.
Splitting off one pair from the last dispatch may
change where it lands on this GPU. The purpose of
this run is to measure the net effect of these costs
and the redistribution. I did not change the first
two products or embedding.

## Addressing

Count rows in strips of 192. Let F be the number of
full grids and T = 260 F + 1. There are 1056 F strips.
The regular writers advance through 4 T consecutive
strips, four at a time. The trailing H = 16 F - 4
strips go to the private pair. In particular 4 T + H
equals the required row count for every F. An optional
partial grid continues to use the ordinary kernels.

Let E = 8 F - 2. At indices 0, 33, 66 through
33 (E - 1) the four strips go directly to the
separate projection pair. For every other index i
the ordinal of its output in the two page ring is
j = i - min(ceil(i / 33), E). The normal projection
computes the inverse as j + min(1 + floor(j / 32), E).
For a diverted strip of ordinal x the original row
is 132 floor(x / 4) + (x mod 4). Each projection
still produces exactly sixteen contributions per
strip, in their original positions. Both small pairs
advance two columns per visit.

All full inputs to L3 were written into slots
0 through F - 2 plus the slot numbered by the
grid count including any tail. The possible short
input is in F. Slot F - 1 is free for intermediate
results until the joined launch finishes. The first
4 E strips of this slot hold the diverted rows.
The next H are private. At F = 8 these two regions
together use 372 of its 1056 strips. They stay
within the existing allocation and each strip
is written once. The normal two page ring retains
its original layout.

## Publication and progress

Three groups on each of sixteen blocks publish the
four-row writer output. Each regular projection
waits for 48 at its dense ordinal. It returns 16
after the last transfers and the regular writers
wait for those returns before reusing a page.
The separate pair also waits for 48 at the start
of each diverted row. The next seven visits reuse
that strip. These rows have separate storage for
the duration of the launch, so no return is needed.

The first three dispatches of the last pair now
have 112, 8 and 10 blocks. A separate stream adds
two more. Each dispatch is downstream of the reset.
The new stream also waits for the middle dispatch
to launch. All 132 blocks must agree to start in
the original bounded check. The new stream runs
two kernels in order so the second gets fresh
shared stages. The second runs only on a successful
admission word, checks that decision before any
multicast and orders the global input for TMA.
No other block can be waiting on its private rows.
The main stream joins all work before reporting
admission to the host, using the slot for the short
grid or reducing the result. A failed admission
still replays the whole bundle. A mapping of the
other five side roles closes the hole left by the
private pair in each existing role permutation.

## Evidence before submission

I tried keeping both passes in one side kernel.
CUDA 13.4.92 produced local memory traffic
in several versions. Forcing a separate device
function also produced a warpgroup serialization
diagnostic. I excluded those approaches. The
two extra launches here allow overlap while
keeping the regular inner loops at four K steps
per unrolled body.

On CUDA 12.8.93 and 13.4.92, 51 kernel bodies
outside this pipeline match the normalized
disassembly of f5f1307a. The five L3 or projection
kernels use at most 168 registers and have no
local stack, spill traffic or warpgroup serialization
diagnostic. The total static integer matrix count is
878, all saturating. The additional bodies contain
copies of the normal operations. The 1792 register
parity checks on the accumulator updates all retain
opposite source banks.

I extracted the row functions into a CPU test and
checked all 15 full and partial combinations. They
cover 67584 strips, 2162688 input and output panel
addresses per direction, 1081344 projected tiles
and all 720 permutations of the side roles. Three
injected faults tested a missing notification,
overlapping storage and a wrong output position.

An independent dependency graph exercised the eight
grid counts, including transfers to cluster peers,
returns from the three computing groups, ring reuse,
publication and the stream join. The largest graph
had 105499729 nodes and 181266164 edges. All eight
completed with no cycle or missing edge in the
checks. Six deliberate faults caused cycles,
count mismatches or a missing ordering edge as
expected. The opening coordinates and admission
tests passed again, including 73101 admission
cases. This models the intended ordering on a CPU.
It cannot establish timing or hardware progress.

I ran the actual host control flow against simulated
device calls with both compilers. Each build passed
33 scenarios, including replay and setup failures.
The checks rejected eleven deliberate faults each.
The CPU arithmetic tests also matched 512 small
outputs, eight standard digests, six activation
prefixes and three additional Rust digests.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 56 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
