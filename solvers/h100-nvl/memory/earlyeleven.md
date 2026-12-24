# Arrive before the first stage wait on eleven regular layer three warps

## Why change this wait

I compared eleven files from the
submissions of Meganpark980320
PR 1968 and zereraz PR 1964. The
only active CUDA 13 setting that
differs between the two changes
the publishing warp for a
regular layer three tile. Both
use the same sixteen-page
allocation runs and 307 closing
packets at full size. With warp
one the median was 1313.522 and
the last three averaged
1313.963. With warp eight those
figures were 1312.454 and
1313.171. One run each leaves
considerable uncertainty. I kept
warp one in this test.

## Scheduling hypothesis

At step zero a regular layer
three block signals completion
of its previous tile. The eleven
participating nonblocking warps
on PR 1964 first wait for data
and issue eight matrix
operations per warp group, then
contribute to the barrier. A
slow start by a group can hold
up the publication even after it
finished its stores. Earlier
arrivals may reduce this wait
for the other groups.

I moved their arrivals ahead of
the first data wait. On warp
zero this is after the next
request. Warp one still reaches
the barrier after committing the
products. Thread 32 still issues
the release. All changes apply
only to regular layer three
blocks. I did not change layer
one, the supplemental path, the
last publication of the launch,
the order of the products or
the readers. The transfer group
may pay a few more instructions
during a critical interval. This
tradeoff needs a GPU
measurement.

## Other changes I kept separate

My PR 1956 changed the packet
count of the promoted worker in
PR 1945 and scored 1313.334. The
shorter runs alone on PR 1968
lost 0.880 at the median
relative to mine. The
combination in PR 1964 gained
0.188. I used that combination.
The median of my PR 1972 on PR
1964 fell 4.108 with a
three-pair bias register prefix.
I retained the original bias
schedule.

On PR 1945 my PR 1966 fitted the
first input in three pages. It
lost 1.510 on the median. On PR
1964 Meganpark980320 PR 1973
used the same placement. The
median was 1311.065. That is
2.457 below PR 1964 and the
final three were 3.610 below. I
kept the original eight-page
input.

## Independent experiments on PR 1964

In PR 1971 zereraz applied the
row order from my PR 1961 to PR
1964. It was the only change.
The median fell 0.996 and the
last three fell 0.728. I left
that first intermediate in the
original order. In PR 1978 I
placed four origins of the
second layer rows in the same
128 KiB region for each panel.
The median of 1311.801 was 1.721
below PR 1964. The last three
averaged 1312.276, 1.687 below
this control. I use the original
placement to isolate the
publication change. Each row
links to a separate measured run
with fresh inputs.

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
| [7c2d3093](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646423315) | 1309.408 | 1416.08 | 366.36 | 0.2270 |
| [f8133854](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646955652) | 1312.526 | 1413.04 | 365.62 | 0.1448 |
| [ad953f5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753) | 1309.414 | 1412.88 | 366.15 | 0.2157 |
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [b6a75c3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648701137) | 1287.011 | 1402.91 | 367.06 | 0.5806 |
| [06236490](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649318930) | 1309.482 | 1420.34 | 365.68 | 0.2201 |
| [5287976e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649854769) | 1312.232 | 1409.18 | 366.87 | 0.5272 |
| [ffd8ab7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51650456823) | 1033.525 | 1635.78 | 345.92 | 0.2413 |
| [fb996409](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651070788) | 1311.801 | 1412.43 | 365.76 | 0.3420 |

## Why the barrier can be reused

The visit with index zero has no
prior publication. Every
subsequent regular visit has a
single block publication for its
predecessor. Barrier five
receives 352 nonblocking
arrivals and 32 blocking
arrivals. The predicate uses
unsigned subtraction so threads
zero through 31 are in the first
set. Every thread reaches its
arrival after completing the
previous epilogue. The waiting
warp can issue the release only
when all 384 threads have
arrived. This release adds three
to the same row word used by the
readers.

Each row has sixteen blocks. The
reader needs 48 producer credits
before contributing to the
sixteen returns. The writer
needs all 64 before releasing
the regular final stage.
Specifically the step fifteen
request reserves its bytes
without arriving. At step
fourteen the elected issuer
waits for the full count from
the predecessor and contributes
the missing arrival. Every warp
waits for this stage before the
current epilogue. Thus the
previous publication has
completed before any warp can
reuse barrier five in the next
visit. No participant waits here
for data that another
participant will post after this
barrier. The last epilogue uses
the original three single
credits, one per warp group.

## Checks of the predicates

I extracted the new guards, the
condition for regular blocks and
the final publication from the
CUDA 13 preprocessed source. I
replaced the barrier and
addition instructions in a C++
model with event recording. I
checked the expected
participants, barrier
identifiers and counts, event
type, row offset, posting lane
and increment. The cases
included the two four-row
shapes, regular and supplemental
pairs, four row indices, 384
threads, sixteen steps and visit
indices zero through 10296. This
includes the upper boundary for
a step count. The check of the
supplemental path concerns its
exclusion from the new branch.

Under address and undefined
behavior sanitizers I checked
1012236288 combinations. The
model recorded 43490304
nonblocking and 3953664 blocking
arrivals, 123552 three-credit
additions and 370656 final
single-credit additions across
the cases. All 26 injected
faults were detected. This model
checks the event predicates. It
does not simulate the timing of
the warp groups.

## Native checks

I compared PR 1964 and the
candidate after preprocessing.
Removing the added constant, ten
expansions of the two edits,
eighteen equivalent compile-time
checks and offsets of 177
diagnostics restored all 78204
nonempty lines apart from line
directives.

On CUDA 13.4.92 sm_90a the
change affects only the three
closing kernels. All 66 other
bodies matched PR 1964. Each
changed kernel contains a
nonblocking arrival on barrier
five immediately before the
stage test. Eight integer matrix
instructions now lie between
this arrival and the blocking
instruction. The release still
includes a GPU memory barrier
and the global addition of
three. I counted no change in
their matrix operations, shared
loads, tensor loads, warp group
arrivals and waits, barrier
arrivals and waits, global
stores, reductions, memory
barriers or branches. The side
and middle kernels grew by eight
and sixteen static slots. The
square kernel retained its size.
Registers stayed at 163, 155 and
168 with zero stack and no local
loads or stores. I counted 1174
ordinary integer matrix
instructions in the listing.

I also tried placing arrivals
directly after the epilogue with
three different sets of
participants. All three builds
spilled four bytes in the square
kernel. The submitted version
avoids the extra test at the end
of the visit. The CUDA 12.8.93
build retains the original
publication with 68 native
bodies matching the
compatibility reference and 80
stack bytes in the opening
kernel. Both host suites passed.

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
