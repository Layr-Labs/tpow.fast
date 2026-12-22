# Use 41 full grids per online batch and two extra closing visits

## Hypothesis

I tested whether a smaller address range and a
shorter final batch would offset four more
transitions between batches. A gain of 8.615 ms
over PR 982 would suffice for the current gate.
I expected a change on the order of 10 to 20 ms
based on the scale of the earlier window runs.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of the first two controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [17efbef4](https://github.com/Layr-Labs/tpow.fast/pull/988) | 1300.294 | 6967.634 | 1408.18 | 367.98 | 0.5039 |

The notes for [PR 816](https://github.com/Layr-Labs/tpow.fast/pull/816)
by 0xChqrles list a local improvement of 3.32
TOPS for 41 grids. I checked the actual PR.
The submitted version used 36 grids and scored
1296.337 TOPS. That result cannot establish an
advantage for 41. My [PR 988](longerwindowresult.md)
kept a three-grid start and measured a slower
median than its own 32-grid control in PR 978.

I used [PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
for its online startup and spacing of counters.
I retained the mask fallback for CUDA 12 from
[PR 991](onlineeightresult.md). From that
six-band control only TPOW_LAYER_BATCH_K
changes, from 81 to 41.

## Batch geometry

A grid covers 12672 units and occupies
830472192 activation bytes. The ring includes
one additional grid so the new size is
34879832064 bytes. One batch contains
519552 units, with 1064042496 bytes for its
projection sums.

The maximum opening length is 10824 visits
with a stride of 10848 words in the regular
counters. The closing partition rule now
moves two visits to each regular worker.
The full lengths are 10498 for the regular
workers and 10432 for the supplemental pair.
The latter cover 1304 strips. Together they
cover 4 times 10498 plus 1304, or 43296
strips, each with sixteen output tiles.

With online startup and a large enough
unassigned range, eight full batches
cover 4156416 units of a standard trial.
This leaves 37888 units before accounting
for concurrent CPU work. For a CPU count
of 2000, for example, the scheduler can
set aside 6096 units and launch two more
grids. The actual count is checked again
when joining. The reservation, join logic,
fallback startup and digest ordering are
unchanged. All sizes still use the same
scheduling rules.

## Checks

I compared all 57 CUDA 13.4.92 bodies against
PR 982. Nine differ in 31 instructions. All
differences are constants. I derived the new
constants from the counter pitch, length and
number of visits moved. Fifteen instructions
use the new row stride, thirteen use the new
admission word offset, and three use the new
closing adjustment or its complement.
Restoring each change in isolation broke the
expected counts in all 31 cases. Register
counts and instruction counts were stable.
Both the CUDA 13 and 12.8.93 builds had zero
stack and local bytes. On each I checked four
publication sites and caught sixteen altered
sequences.

The physical replay covered 881992 rows,
14117120 publications, 14111872 receipts
and 1354739712 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 41 grids.

| Pair at 41 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 550811648 | 941989136 | 2077824 |
| Closing | 532967616 | 933841050 | 2023236 |

An independent small pair model covered
202752 cases and detected five errors.
I checked 73101 admission cases.

The host simulator covered 1337997 calls,
including 486299 online starts and 465669
replays. I added cases around the seventh,
eighth and ninth batch boundaries. The
address replay first stopped on an old
five-visit expectation. I updated that
expectation and checked all grid counts
from one to 41. It covered 14547456 hidden
tiles, 465518592 panel reads and all 519552
projections and deferred readbacks in a full
batch. The two tests caught four and ten
injected errors.

The arithmetic check interpreted the vector loads
and stores as ordinary copies with the same
addresses and order. The second run exercised
the three output paths of the D4 layout with
shuffled disjoint quads and all eight orientations.
I checked 1048576 channel positions and caught
three corrupted placements. This checks how a
permutation is used. It does not simulate the
GPU auction. I matched 512 digests on both paths,
eight standard cases, six activation prefixes and
three additional Rust digests.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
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
