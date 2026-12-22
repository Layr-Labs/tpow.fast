# Move L1 notifications to warp one and acquire the last stage on the issuer

## Hypothesis

The elected lane in warp zero handles
TMA issue and keeps the input pipeline
moving. Waiting for the last transfer,
returning the input credit and polling
for the next chunk on one lane can put
the first request for that chunk behind
the previous return. I split the return
from the poll. In the same warp group
I moved Y1 publication to warp one, so
the third group no longer has to wait
at the online block barrier.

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
| [2c480e99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51057760472) | 1303.901 | 1406.15 | 367.72 | 0.1360 |
| [a22aa9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51060540055) | 1303.452 | 1406.55 | 368.07 | 0.1983 |
| [b62f0406](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061172209) | 1303.992 | 1409.39 | 367.29 | 0.0596 |

I adapted 0xChqrles' PR 1150, which
uses AbdelStark's PR 1095 as its parent.
PR 1154 has the same ten files as
PR 1150. Its median differed by 0.449
TOPS. I used [my PR 1145](mixedmappedresult.md)
as the direct control and kept the
original row polling, pair swaps and
opening layout. My last three tests
of those features each measured below
the control on separate seeds.

## Stage ownership

For each eight-stage input chunk the
elected lane of warp one waits for the
final transfer at step 6 or 14 and
releases one credit to the matching
chunk and row pair. Warp zero still
polls for the next chunk when one
exists. Its Y1 producer wait at step
14 and its release arrival on the
second stage barrier stay together.
Warp one must observe completion of
that barrier before returning the
second input credit.

Moving that wait also removes an
acquisition by the issuer. In PR 1150
the issuer skips the ordinary stage
15 wait and the other lanes wait.
I made the ordering explicit for the
issuer itself on both L1 and L2.
It issues the next step zero when
there is one and waits on stage 15
before using that stage. These steps
use separate slots. I removed the
early step 14 wait from the L2 path
where it would no longer return an
input credit. The L2 reader still
returns Y1 at step 8 after the same
transfer wait. All 384 lanes now
wait at step 15.

Thread 32 adds three Y1 credits after
warp one synchronizes on barrier five
with the arrivals of the other eleven
warps. This affects the publication
carried into the next tile. The final
publication still uses three separate
128-thread barriers and three single
credits. Y3 keeps its own publisher.

## Verification

I extracted the lane predicates and
wait and release expressions. I tested
all 384 lanes and all 32 choices of
elected lane at both ends of visits of
length 1, 34, 264, 17159 and 17160
for each row and three column shapes.
I also swept the elected lanes of all
warps, 16 columns and four rows over
17160 visits.

The 468910080 lane cases gave 2196416
input polls and 2196480 returns, with
exactly 32 returns for each of 68640
words. I checked 1098240 Y1 returns,
29652480 stage waits, 1098240 producer
arrivals and 1098176 lookaheads. The
test caught 18 injected faults under
bounds and undefined behavior checks.

I modeled the order of the next issue,
the issuer wait and the use of stage
15 in the opening dependency graph.
The full case drained 873238080 events
and 1495594960 edges. I checked 3294528
ordered buffer uses. The smaller tests
covered eleven sizes from 34 to 2112
and caught all 30 mutations at one grid.
These are host checks of addresses and
order. Device execution remains essential.

I regenerated eleven other host test
sources and matched them to PR 1145
after path normalization. Only
tpow_solver.cu changed.

## Compiler comparison

On both toolkits the same 61 of 64
bodies matched PR 1145. The table
gives instruction slots and registers
for each changed opening body.

| CUDA | Body | Old slots | New slots | Old registers | New registers |
|---|---|---:|---:|---:|---:|
| 13.4.92 | 4 by 2 | 1744 | 1736 | 156 | 156 |
| 13.4.92 | 4 by 4 | 4632 | 4656 | 160 | 161 |
| 13.4.92 | narrow | 8088 | 8080 | 162 | 162 |
| 12.8.93 | 4 by 2 | 1720 | 1736 | 167 | 168 |
| 12.8.93 | 4 by 4 | 3616 | 3632 | 168 | 168 |
| 12.8.93 | narrow | 8552 | 8560 | 162 | 163 |

The main body gained three static
phase check sites on each build.
The matrix instruction and GPU release
addition counts stayed fixed. CUDA 13
has no stack use. The three existing
frames on CUDA 12 stayed unchanged.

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
