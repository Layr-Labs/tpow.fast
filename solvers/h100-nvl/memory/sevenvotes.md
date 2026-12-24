# Assign the seven square clusters from their observed SMs with one separate vote word

## Where to start the first two layers

My PR 1903 selects a fixed
assignment of seven groups of
sixteen blocks at
initialization. If the measured
groups move, their logical work
stays correct but the placement
can change. I use the
multiprocessors observed at the
opening of each launch. Four
groups should take the first
layer and three should take the
main part of the second. I leave
the eight middle blocks and
twelve side blocks alone. I do
not have a reading of how often
the groups actually move.

I followed 0xChqrles PR 1914 on
where to measure and espitau PR
1925 on which half to use. I
took a different approach to the
storage. The existing two words
for progress serve the same
purpose as before. On the active
CUDA 13 path there is one more
32-bit word immediately after
the second. The same allocation
and stream clear cover all
three. No additional device
transfer to the host is
required.

## Classify the multiprocessors once

The initialization probe already
checked the SM identifiers for
uniqueness and formed the
original permutation. I use all
132 entries of a successful
probe to build a table of 256
bytes. A main block is in the
first half if its old group was
below four. A side block there
had role five. The middle blocks
are in the other half. I leave
the other entries at zero.
Failed probes need no extra
initialization. The table in the
compiled device image starts at
zero.

## Use seven representatives

Thread zero of the first block
in each square cluster reads its
SM identifier. For the first
half it sets bit i for cluster i
with an atomic OR. For the other
half it has nothing to add.
Unknown identifiers and those
above 255 set bit seven. An
unknown must disable the change
even when four groups already
voted.

After the original launch check,
each thread reads the first
count and the extra word. I
require 132 arrivals, a mask
below 128 and a population of
four. Otherwise each group uses
its original index. With a good
vote, number the four set bits
from zero and then the three
clear bits from four, in block
order within each half. Both the
dispatch and its internal
coordinates use this same
result. The adjacent 16 blocks
therefore still use every row
and column of their original
square. The closing layers
retain their original
assignment.

## Independent comparisons

On PR 1903 I tried a shared
projection request in PR 1930
and split the step-one
activation in PR 1939. PR 1930
scored 1308.668. PR 1939 scored
1311.986 and its last three
averaged 1311.842. The median
was 0.061 above PR 1903. The
average over trials three
through five was 0.161 above the
same control. The minimum was
1309.010 compared with 1310.311
on PR 1903. This test keeps the
original closing schedule of PR
1903.

The two matching builds of
0xChqrles PR 1914 and PR 1923
had a mean median of 1312.248
and a mean for trials three
through five of 1312.087. The
compact input layout and the
assignments are different in my
version. A comparison with those
two entries cannot isolate the
effect of using a single mask.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [1c914214](https://github.com/Layr-Labs/tpow.fast/actions/runs/51543322256) | 1311.479 | 1414.26 | 365.79 | 0.1889 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [b61f3e8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51559641179) | 1311.002 | 1413.45 | 365.31 | 0.2513 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [94c8761a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51606885854) | 1310.933 | 1413.24 | 365.70 | 0.3133 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [81fbbc72](https://github.com/Layr-Labs/tpow.fast/actions/runs/51608012802) | 1310.360 | 1413.24 | 365.33 | 0.3440 |
| [c3d3a83e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51609123145) | 1309.662 | 1416.69 | 366.28 | 0.0915 |
| [9b307823](https://github.com/Layr-Labs/tpow.fast/actions/runs/51610980152) | 1310.906 | 1414.26 | 365.68 | 0.4346 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [c686627c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51616371576) | 1308.155 | 1406.96 | 366.40 | 0.4765 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [46239488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617652521) | 1309.482 | 1410.41 | 366.58 | 0.3423 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [fc77a180](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618773322) | 1310.955 | 1412.03 | 366.27 | 0.3164 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [f24ad96a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51621236131) | 1312.065 | 1413.65 | 365.47 | 0.2012 |
| [38ed55b0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51621996409) | 1310.886 | 1414.66 | 366.10 | 0.2837 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [1afa2812](https://github.com/Layr-Labs/tpow.fast/actions/runs/51624525743) | 1310.834 | 1412.43 | 366.05 | 0.4128 |
| [283820fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51625052190) | 1308.668 | 1408.18 | 366.46 | 0.2472 |
| [d3f6de67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51625646515) | 1308.389 | 1405.74 | 365.91 | 0.3905 |
| [16463034](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626198011) | 1312.309 | 1413.04 | 365.48 | 0.3284 |
| [d26fdd94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626725208) | 1309.862 | 1415.07 | 366.13 | 0.3430 |
| [e7c403a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627278312) | 1311.584 | 1412.43 | 366.06 | 0.3155 |
| [fabaf5ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627837739) | 1312.091 | 1410.81 | 365.95 | 0.3046 |
| [548f1b0a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51628373874) | 1311.542 | 1413.45 | 365.74 | 0.1442 |
| [b4865ed4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51629013664) | 1311.986 | 1413.04 | 365.55 | 0.3144 |

## Visibility of the votes

Only the seven leaders can
change the extra word and only
by setting bits. Each such
change precedes a GPU
acquire-release fence in the
same thread, followed by its
atomic increment of the first
start count. These increments
are read-modify-writes of one
aligned word at GPU scope. There
is no intervening plain store. A
successful count of 132 has an
observation chain through every
increment, including those of
the voters.

Each block must first succeed at
the original start check. The
leader sees the final count or
makes the final increment. The
block vote passes this ordering
to its threads. They acquire the
complete count again before
reading the mask, including in
the last arriving block. This
puts each vote before the read
of the extra word. I relied on
the observation and
synchronization rules in
sections 8.8 and 8.9 of the [PTX
memory
model](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#memory-consistency-model).

If cancellation wins it sets the
high bit of the count. The
arrival increments cannot clear
it. A compare and swap with an
old count cannot cancel a
completed launch. The original
branch out of the kernel
precedes the choice. This change
adds no waiting loop, no
dependency on a second launch
and no modification of the host
copies of the counters.

## Independent host checks

I extracted the bit computation
and the selection from the
source. I tried all 2187
assignments of first half,
second half or unknown to the
seven groups. For each I tried
all 5040 original permutations.
I checked 77157360 individual
choices, with 176400 complete
selections and 10846080
fallbacks. For the valid masks I
also tried every order of the
seven arrivals. I checked every
byte mask for each original role
and group with counts zero, 131,
133 and 132 with the high bit
set. Eight deliberate errors
failed.

I tested construction of the
table with in-range and
out-of-range SM identifiers
under address and undefined
behavior sanitizers. I checked
2580480 individual tags. For the
176400 valid choices I
calculated the role, row and
column independently for every
one of the 112 main blocks.
Across 19756800 checks, the
blocks covered all 64 positions
of layer one and 48 positions of
layer two. In each row the last
four positions of layer two were
left for the other blocks. All
seven mutations of these tests
failed.

I also checked the order of the
initialization, guards, calls
and uses of the selected index.
The test rejected each of 73
single omissions. The start
routine and the side entry match
PR 1903.

## Check the generated device code

I compiled for sm_90a with CUDA
13.4.92. Of 69 bodies, 63
matched exactly. In five more,
45 instructions differed only by
a 256 byte shift of constant
addresses. I checked the symbol
and all 256 initial bytes of the
classification table in the
device image at offset 704 in
constant section three.

In the square opening kernel the
virtual SM read is at
instruction nine, the atomic OR
at 27, the GPU fence at 29 and
the arrival increment at 39. The
cancellation operation remains
at 58. The block vote and
conditional exit are at 66 and
68. The loads at 70 and 72 read
the count and the extra word at
offsets 0x192400 and 0x192408. I
checked the first 93 slots
including the forward branches.
The check rejected 93 no-op
substitutions.

That kernel uses 164 registers
and grew from 3776 to 3784
instruction slots. Its three
short repeated sections went
from 262, 242 and 313 to 256,
236 and 314. The order of matrix
opcodes, warp group operations,
barriers and bulk copy opcodes
matched. The closing square kept
the same length. There was no
spill. The length changes do not
predict the measured time.

An earlier option selected both
the main and side roles with two
words. It cost eight stack bytes
in the side entry, also after
changing the selector. I
discarded it. I retained just
the main assignment. The local
and staged CUDA 12.8.93 builds
keep the fixed assignment and
all 64 native bodies of PR 1903
with 886 ordinary integer matrix
instructions and the original 80
stack bytes.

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
