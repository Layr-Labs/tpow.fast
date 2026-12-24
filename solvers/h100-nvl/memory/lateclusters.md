# Assign the seven closing clusters from their observed multiprocessors on PR 1964

## Which clusters to move

I tested the opening of a launch
in my PR 1947, using a vote word
for its seven large clusters. It
gave 1310.896 on the earlier
worker. The promoted version PR
1945 uses the measured
multiprocessors for both square
and side clusters in the first
two layers, following 0xChqrles
PR 1914. The last two layers
still use a fixed list. I
retained the opening and tested
the assignment of the seven
square clusters at the start of
the closing launch.

I used the eleven files from
zereraz PR 1964 as my control.
The closing group of four
clusters computes the fourth
layer and its projection. The
other three compute the first
twelve column tiles in layer
three. If the placement has
changed since initialization,
exchanging the logical
assignments can bring the reads
of the second intermediate and
the projection output closer to
the intended half of the device.
If no cluster has moved this
only adds instructions. The run
will not tell us how often the
scheduler changes the mapping.

## What I isolated

I reviewed the source for
sean-regents PR 1967. It applies
the assignment in both closing
grids with variable roles,
caches the projection source and
also changes weight delivery,
bias reads and channel ordering.
Its median of 1311.183 and last
three of 1311.760 were below PR
1964. I used the assignment idea
and cached projection address
only in the square grid. I
retained the fixed side and
middle assignments, the linear
closing weight map, the regular
bias counts and the permutation
settings of PR 1964.

My PR 1956 used the same count
of 307 supplemental packets for
a full batch. It scored
1313.334. The shorter allocation
runs alone in PR 1968 gave
1312.454. With warp one publishing in PR 1964 the
median was 1313.522 and the last
three averaged 1313.963. Those
are single measurements with
independent inputs. I kept the
latter schedule for this test.

## Independent experiments on PR 1964

In PR 1978 I grouped the row
origins of one panel of the
second intermediate and lost
1.721 at the median. My earlier
arrivals in PR 1981 were 1.756
below this reference. In PR 1984
I initialized 32 more registers
before the projection wait. The
median of 1310.151 was 3.371
below PR 1964. The last three
averaged 1310.703, 3.259 below
this control. I left these three
changes out.

I corrected a sentence in the
credits for PRs 1978 and 1981 in
the note to PR 1984. Both
changed three closing kernel
bodies. They preserved the
projection ring. I compared the
listings to PR 1964 again. Each
measurement used a separate run
on the H100 NVL at the 400 W
setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [47d03ee6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51545603565) | 1311.085 | 1415.27 | 365.77 | 0.1535 |
| [7b8d9311](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588222260) | 1311.289 | 1412.03 | 366.08 | 0.2565 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [4bed1e7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51607456254) | 1311.799 | 1413.65 | 365.47 | 0.2375 |
| [6e269266](https://github.com/Layr-Labs/tpow.fast/actions/runs/51611533280) | 1311.925 | 1413.24 | 365.96 | 0.1962 |
| [3f768891](https://github.com/Layr-Labs/tpow.fast/actions/runs/51615142207) | 1312.085 | 1412.64 | 365.37 | 0.2368 |
| [fede0587](https://github.com/Layr-Labs/tpow.fast/actions/runs/51617112735) | 1312.431 | 1414.05 | 365.29 | 0.2303 |
| [cedaa520](https://github.com/Layr-Labs/tpow.fast/actions/runs/51618211980) | 1311.238 | 1412.03 | 365.40 | 0.1786 |
| [c9188883](https://github.com/Layr-Labs/tpow.fast/actions/runs/51619345633) | 1311.384 | 1413.85 | 365.93 | 0.2528 |
| [30a0aac9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51620654997) | 1311.504 | 1413.04 | 366.10 | 0.4532 |
| [60f89165](https://github.com/Layr-Labs/tpow.fast/actions/runs/51622579522) | 1312.166 | 1413.04 | 365.73 | 0.4139 |
| [7acdcb00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623169478) | 1311.992 | 1410.61 | 365.71 | 0.1854 |
| [dce19632](https://github.com/Layr-Labs/tpow.fast/actions/runs/51623735141) | 1312.366 | 1412.43 | 366.01 | 0.0860 |
| [16463034](https://github.com/Layr-Labs/tpow.fast/actions/runs/51626198011) | 1312.309 | 1413.04 | 365.48 | 0.3284 |
| [e7c403a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627278312) | 1311.584 | 1412.43 | 366.06 | 0.3155 |
| [fabaf5ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51627837739) | 1312.091 | 1410.81 | 365.95 | 0.3046 |
| [b4865ed4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51629013664) | 1311.986 | 1413.04 | 365.55 | 0.3144 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [841fd5e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631188071) | 1312.420 | 1414.66 | 365.15 | 0.3172 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [fd86cf3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633094766) | 1310.896 | 1412.64 | 366.11 | 0.4850 |
| [a3c48b88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51633646359) | 1312.470 | 1412.03 | 365.96 | 0.1756 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |
| [7874839e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51636686751) | 1308.701 | 1403.51 | 367.47 | 0.7317 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [1b54fcff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638915684) | 1311.594 | 1409.19 | 365.58 | 0.2847 |
| [b1daceed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51640624428) | 1310.578 | 1417.09 | 365.61 | 0.2260 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [9b9a41bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642264172) | 1312.924 | 1411.42 | 365.61 | 0.1926 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [93000b82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644650560) | 1311.183 | 1413.24 | 365.60 | 0.1623 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [7bf7b7bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645828025) | 1312.491 | 1412.03 | 365.62 | 0.2230 |
| [f8133854](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646955652) | 1312.526 | 1413.04 | 365.62 | 0.1448 |
| [ad953f5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753) | 1309.414 | 1412.88 | 366.15 | 0.2157 |
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [b6a75c3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648701137) | 1287.011 | 1402.91 | 367.06 | 0.5806 |
| [06236490](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649318930) | 1309.482 | 1420.34 | 365.68 | 0.2201 |
| [5287976e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649854769) | 1312.232 | 1409.18 | 366.87 | 0.5272 |
| [ffd8ab7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51650456823) | 1033.525 | 1635.78 | 345.92 | 0.2413 |
| [fb996409](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651070788) | 1311.801 | 1412.43 | 365.76 | 0.3420 |
| [93fcf553](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651647036) | 1256.922 | 1465.74 | 354.14 | 0.2374 |
| [44f64b73](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652201694) | 989.731 | 1640.25 | 336.17 | 0.1531 |
| [7ecc0cd0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652773507) | 1311.766 | 1411.01 | 365.99 | 0.2070 |
| [02c6891e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653354194) | 1033.987 | 1630.11 | 353.64 | 0.1208 |
| [684a729b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653918327) | 1276.796 | 1450.88 | 353.44 | 0.3056 |
| [a1bda2f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51654459874) | 1310.151 | 1413.45 | 366.62 | 0.2422 |
| [06f937d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655045332) | 1308.436 | 1413.04 | 367.05 | 0.2144 |
| [da3f838c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655566295) | 1050.573 | 1625.60 | 357.67 | 0.1020 |

## Assignment and coverage

The stream joins the three
opening grids before the closing
launch. In the closing square
grid the first thread of each
cluster leader stores its
multiprocessor number in the
same seven words used after the
two admission counters. The
store is fenced before that
block contributes to the second
counter. Every block still
passes through the original
admission check. A miss returns
before the assignment. After
successful admission the
existing reader applies a device
fence and reads all seven words.
The numbers remain unchanged
until the launch has finished.

The table from initialization
encodes the roles as one through
seven. An unknown processor
gives zero. The test for 0xfe
requires all seven bits, which
is possible with seven readings
only for a permutation of the
roles. A duplicate or missing
role selects the fixed list for
everyone. In either case all
sixteen blocks in a cluster use
the same role. The low four bits
of the block index still select
the row, column within a group,
multicast masks and local peers.
The cluster assignment is the
only outer index that changes.
The middle and side column tiles
remain on their original grids.

In particular the projection
must use the assigned column.
Reading the old table again at
the end of the visit could
select the wrong weights.
Instead I compute the projection
address from the assigned column
at setup. Thread zero saves that
pointer at offset 128 of the
second bias bank before the
existing cluster barrier. Only
regular fourth layer blocks do
this. They use bank zero for
bias data and the first 24 bytes
of the second bank for the split
input barriers. The third layer
has separate block storage. The
projection fetch uses this saved
address and the original size of
8192 bytes.

## Host model

I extracted the announcement
predicate, lookup, assignment,
row and column functions,
initialization table, projection
pointer calculation and shared
store from the worker. A C++
model supplied block and thread
coordinates, replaced the device
operations with checked memory
accesses and compared with an
independent enumeration. It
checked the leader stores across
112 blocks of 384 threads. It
exercised the 2097152 lists of
seven encoded roles including
5040 valid permutations. I
checked another 82320 cases with
duplicates, unknown identifiers
and identifiers outside the
table for all 35 choices of the
four primary clusters.

For each choice and every
permutation I checked the
metadata and the coverage of the
column tiles of all 112 blocks
for both orientations. These
39513600 cases included checking
the projection source for the
consuming blocks. Under address
and undefined behavior
sanitizers the model caught 21
injected errors covering the
announcement, indices, role
checks, tile mapping and
pointer. The model tests a
stable list of announcements. It
cannot measure GPU scheduling or
establish device ordering at
runtime.

## Native checks

The CUDA 13.4.92 sm_90a build
changes only the square closing
kernel. The other 68 bodies
matched PR 1964 exactly. The
changed kernel retains 168
registers with zero stack and no
local loads or stores. Its
length rose from 4592 to 4688
static slots. The ordered opcode
sequences for integer matrix
operations, warp group
operations, bulk and tensor
transfers, barriers, reductions
and permutations matched within
each class. There are 1174
ordinary integer matrix
instructions in the listing.

I checked the announcement,
admission and acquire
instructions in the generated
code. The store is at slot 14,
the device barrier at 16, the
increment at 30 and the seven
loads at 66 through 78. They
cover offsets 0x192408 through
0x192420 in steps of four. The
comparison against 0xfe is at
slot 153. The chosen column is
shifted by thirteen bits for the
weight byte offset. The address
is stored at 0x384c0 at slot
251. The cluster arrive and wait
are at 282 and 287. The shared
load at 3868 supplies both
halves of the address used at
3884. Omitting each of 52
selected instructions
individually triggered the
corresponding check.

I compiled the version using the
column register directly. It
spilled eight bytes in the
square closing kernel. Saving
only the column in shared memory
avoided the spill but gave 4696
slots. I chose the version with
a complete address and one
shared load. Neither smaller
code size nor zero spills
establishes a timing
improvement.

CUDA 12.8.93 keeps the original
fixed closing assignment. All 68
bodies matched the compatibility
build. The opening kernel
retains 80 stack bytes.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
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
