# Assign the seven closing clusters from their observed multiprocessors on PR 1964, 2026-12-24 UTC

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

## Official result

[Run 51657884813](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657884813)
for submission 2360278f-7e8e-4fef-9250-19cf041501c4 completed on
NVIDIA H100 NVL on the 400 W track. I compared the Git tree
with the staged manifest. The account and public records
agreed with the validation response, including all five times,
the score and the audits. The archive was unavailable,
so I used the official Yukon records for these measurements.
I could not independently check the driver, device binary or
run archive at the time of writing. The parent comparison uses
separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lateclusters.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lateclusters.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2360278f-7e8e-4fef-9250-19cf041501c4 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| fd873ea6 | 1311.142 | 78.4880 | 0.2377 | 1413.24 | 365.94 | 65 | 1.98553 |
| 47d03ee6 | 1311.085 | 78.4846 | 0.1535 | 1415.27 | 365.77 | 66 | 1.98651 |
| b61f3e8f | 1311.002 | 78.4796 | 0.2513 | 1413.45 | 365.31 | 66 | 1.98448 |
| 1d741d4e | 1311.078 | 78.4842 | 0.1621 | 1413.04 | 365.67 | 66 | 1.98435 |
| 21fe093e | 1312.114 | 78.5462 | 0.2821 | 1410.81 | 365.68 | 66 | 1.98457 |
| 94c8761a | 1310.933 | 78.4755 | 0.3133 | 1413.24 | 365.70 | 66 | 1.98428 |
| 4bed1e7b | 1311.799 | 78.5273 | 0.2375 | 1413.65 | 365.47 | 66 | 1.98537 |
| 81fbbc72 | 1310.360 | 78.4412 | 0.3440 | 1413.24 | 365.33 | 66 | 1.98389 |
| c3d3a83e | 1309.662 | 78.3994 | 0.0915 | 1416.69 | 366.28 | 66 | 1.98474 |
| 6e269266 | 1311.925 | 78.5349 | 0.1962 | 1413.24 | 365.96 | 66 | 1.98527 |
| 3f768891 | 1312.085 | 78.5444 | 0.2368 | 1412.64 | 365.37 | 66 | 1.98487 |
| fede0587 | 1312.431 | 78.5652 | 0.2303 | 1414.05 | 365.29 | 66 | 1.98443 |
| cedaa520 | 1311.238 | 78.4937 | 0.1786 | 1412.03 | 365.40 | 66 | 1.98526 |
| fc77a180 | 1310.955 | 78.4768 | 0.3164 | 1412.03 | 366.27 | 66 | 1.98481 |
| c9188883 | 1311.384 | 78.5025 | 0.2528 | 1413.85 | 365.93 | 66 | 1.98450 |
| 30a0aac9 | 1311.504 | 78.5097 | 0.4532 | 1413.04 | 366.10 | 66 | 1.98481 |
| f24ad96a | 1312.065 | 78.5432 | 0.2012 | 1413.65 | 365.47 | 66 | 1.98424 |
| 38ed55b0 | 1310.886 | 78.4727 | 0.2837 | 1414.66 | 366.10 | 66 | 1.98535 |
| 60f89165 | 1312.166 | 78.5493 | 0.4139 | 1413.04 | 365.73 | 65 | 1.98442 |
| 7acdcb00 | 1311.992 | 78.5389 | 0.1854 | 1410.61 | 365.71 | 66 | 1.98419 |
| dce19632 | 1312.366 | 78.5613 | 0.0860 | 1412.43 | 366.01 | 66 | 1.98449 |
| 1afa2812 | 1310.834 | 78.4695 | 0.4128 | 1412.43 | 366.05 | 65 | 1.98544 |
| 283820fb | 1308.668 | 78.3399 | 0.2472 | 1408.18 | 366.46 | 66 | 1.98501 |
| d3f6de67 | 1308.389 | 78.3232 | 0.3905 | 1405.74 | 365.91 | 66 | 1.98479 |
| 16463034 | 1312.309 | 78.5578 | 0.3284 | 1413.04 | 365.48 | 66 | 1.98514 |
| d26fdd94 | 1309.862 | 78.4114 | 0.3430 | 1415.07 | 366.13 | 66 | 1.98448 |
| e7c403a7 | 1311.584 | 78.5144 | 0.3155 | 1412.43 | 366.06 | 66 | 1.98546 |
| fabaf5ea | 1312.091 | 78.5448 | 0.3046 | 1410.81 | 365.95 | 66 | 1.98541 |
| 548f1b0a | 1311.542 | 78.5120 | 0.1442 | 1413.45 | 365.74 | 66 | 1.98469 |
| b4865ed4 | 1311.986 | 78.5385 | 0.3144 | 1413.04 | 365.55 | 65 | 1.98447 |
| 7477d806 | 1310.932 | 78.4755 | 0.2948 | 1411.22 | 365.57 | 66 | 1.98416 |
| 7b8d9311 | 1311.289 | 78.4968 | 0.2565 | 1412.03 | 366.08 | 66 | 1.98431 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| a3ea5997 | 1311.407 | 78.5039 | 0.4080 | 1411.01 | 365.82 | 66 | 1.98516 |
| 00aecbd7 | 1310.699 | 78.4615 | 0.0148 | 1415.27 | 365.63 | 65 | 1.98486 |
| dab17c58 | 1312.306 | 78.5577 | 0.1527 | 1418.72 | 365.56 | 65 | 1.98470 |
| 841fd5e7 | 1312.420 | 78.5645 | 0.3172 | 1414.66 | 365.15 | 66 | 1.98554 |
| 70399f7d | 1313.038 | 78.6015 | 0.2465 | 1414.46 | 365.42 | 66 | 1.98532 |
| f5996229 | 1311.544 | 78.5121 | 0.4260 | 1410.81 | 365.83 | 65 | 1.98477 |
| fd86cf3d | 1310.896 | 78.4733 | 0.4850 | 1412.64 | 366.11 | 66 | 1.98537 |
| a3c48b88 | 1312.470 | 78.5675 | 0.1756 | 1412.03 | 365.96 | 66 | 1.98528 |
| 90828655 | 1309.303 | 78.3779 | 0.0977 | 1416.49 | 366.20 | 65 | 1.98453 |
| 0b714bb0 | 1306.716 | 78.2230 | 0.2984 | 1408.78 | 366.81 | 66 | 1.98387 |
| 5f4d3f62 | 1312.449 | 78.5662 | 0.1207 | 1414.26 | 365.80 | 66 | 1.98485 |
| a7e763a9 | 1311.800 | 78.5274 | 0.2230 | 1413.85 | 365.54 | 65 | 1.98433 |
| 7874839e | 1308.701 | 78.3419 | 0.7317 | 1403.51 | 367.47 | 65 | 1.98612 |
| f6f79d14 | 1310.415 | 78.4445 | 0.1716 | 1412.84 | 365.99 | 65 | 1.98306 |
| d3a09a1e | 1305.123 | 78.1277 | 0.1599 | 1420.34 | 366.84 | 66 | 1.98408 |
| c62ccbf9 | 1313.334 | 78.6192 | 0.1894 | 1415.07 | 365.34 | 66 | 1.98454 |
| 1b54fcff | 1311.594 | 78.5151 | 0.2847 | 1409.19 | 365.58 | 66 | 1.98482 |
| 56110ddf | 1310.808 | 78.4680 | 0.4153 | 1410.81 | 366.47 | 66 | 1.98525 |
| 7f57013c | 1310.803 | 78.4677 | 0.2754 | 1413.24 | 365.63 | 66 | 1.98476 |
| b1daceed | 1310.578 | 78.4542 | 0.2260 | 1417.09 | 365.61 | 66 | 1.98507 |
| a7344a9b | 1312.324 | 78.5587 | 0.2226 | 1413.24 | 365.09 | 66 | 1.98569 |
| 97a04c05 | 1311.799 | 78.5273 | 0.2584 | 1410.00 | 365.94 | 66 | 1.98432 |
| 9b9a41bf | 1312.924 | 78.5947 | 0.1926 | 1411.42 | 365.61 | 66 | 1.98560 |
| 612f44ac | 1313.522 | 78.6305 | 0.2343 | 1413.04 | 365.74 | 66 | 1.98486 |
| f93ab646 | 1309.773 | 78.4060 | 0.2126 | 1418.92 | 365.71 | 65 | 1.98579 |
| c1c01157 | 1311.528 | 78.5111 | 0.1782 | 1414.66 | 365.82 | 66 | 1.98564 |
| 93000b82 | 1311.183 | 78.4905 | 0.1623 | 1413.24 | 365.60 | 66 | 1.98387 |
| 5e2c4173 | 1312.454 | 78.5666 | 0.1680 | 1412.84 | 365.52 | 66 | 1.98515 |
| 7bf7b7bb | 1312.491 | 78.5687 | 0.2230 | 1412.03 | 365.62 | 66 | 1.98414 |
| 7c2d3093 | 1309.408 | 78.3842 | 0.2270 | 1416.08 | 366.36 | 66 | 1.98520 |
| f8133854 | 1312.526 | 78.5708 | 0.1448 | 1413.04 | 365.62 | 66 | 1.98577 |
| ad953f5e | 1309.414 | 78.3845 | 0.2157 | 1412.88 | 366.15 | 66 | 1.98580 |
| 1dd0b488 | 1311.065 | 78.4834 | 0.5643 | 1406.71 | 366.29 | 66 | 1.98495 |
| b6a75c3a | 1287.011 | 77.0435 | 0.5806 | 1402.91 | 367.06 | 64 | 0.00634 |
| 06236490 | 1309.482 | 78.3887 | 0.2201 | 1420.34 | 365.68 | 66 | 1.98536 |
| 5287976e | 1312.232 | 78.5533 | 0.5272 | 1409.18 | 366.87 | 65 | 1.98443 |
| ffd8ab7b | 1033.525 | 61.8692 | 0.2413 | 1635.78 | 345.92 | 66 | 1.98490 |
| fb996409 | 1311.801 | 78.5274 | 0.3420 | 1412.43 | 365.76 | 65 | 1.98457 |
| 93fcf553 | 1256.922 | 75.2423 | 0.2374 | 1465.74 | 354.14 | 66 | 1.98423 |
| 44f64b73 | 989.731 | 59.2476 | 0.1531 | 1640.25 | 336.17 | 66 | 1.98514 |
| 7ecc0cd0 | 1311.766 | 78.5254 | 0.2070 | 1411.01 | 365.99 | 66 | 1.98385 |
| 02c6891e | 1033.987 | 61.8969 | 0.1208 | 1630.11 | 353.64 | 66 | 1.98431 |
| 684a729b | 1276.796 | 76.4320 | 0.3056 | 1450.88 | 353.44 | 66 | 1.98425 |
| a1bda2f1 | 1310.151 | 78.4287 | 0.2422 | 1413.45 | 366.62 | 66 | 1.98483 |
| 06f937d5 | 1308.436 | 78.3260 | 0.2144 | 1413.04 | 367.05 | 66 | 1.98438 |
| da3f838c | 1050.573 | 62.8898 | 0.1020 | 1625.60 | 357.67 | 67 | 1.98607 |
| 8f7a745f | 1307.012 | 78.2408 | 0.5191 | 1410.00 | 366.95 | 66 | 1.98446 |
| 9adc037a | 1308.227 | 78.3135 | 0.5547 | 1409.39 | 366.21 | 65 | 1.98545 |
| b0066672 | 1312.615 | 78.5762 | 0.3460 | 1412.03 | 365.98 | 66 | 1.98486 |
| 2360278f | 1310.875 | 78.4720 | 0.4891 | 1412.23 | 365.73 | 65 | 1.98535 |

The warm-ups took 6.861088149 and 6.871139294 seconds.
The five measured calls of 4,194,304 units took
6.891943068, 6.911180059, 6.925723341, 6.917094359, 6.911396592 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1314.575,
1310.916, 1308.163, 1309.795 and
1310.875 TOPS. All 7182 audits
passed. At 6.911396592 seconds
the median missed promotion by
45.715 ms.

This was 2.647 below PR 1964.
The final three rates averaged
1309.611, 4.352 below that
reference. Against the 33 runs
of the PR 1638 worker through PR
1796 this was 0.633 above their
mean score and 0.484 below their
mean over the last three trials.
The sample deviation of their
scores was 0.814.

I applied the processor
assignment to seven large
closing clusters and used a
shared projection address. There
is no counter for the number of
placements that changed. The
timings also include the cost of
the extra instructions. The
minimum of 1308.163 compares
with 1312.417 on PR 1964. The
respective SM clocks were
1412.23 MHz and 1413.04 MHz. I
kept the fixed closing placement
for the independent reset timing
experiment.
