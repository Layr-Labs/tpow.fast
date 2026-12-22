# Store all 32 weight panels for a 256-column strip in one contiguous region

## Hypothesis

I tested grouping each column strip’s weight
panels in physical memory. Each regular
block visits the same output strip many
times and walks through consecutive pairs
of panels. Previously the two panels were
512 KiB apart. Reducing the stride to 32 KiB
keeps the entire walk inside a one MiB
interval. It also spreads simultaneous
requests for different strips farther apart.
I wanted to measure the net effect on time
under the power limit. I would need about
one watt less sustained power at unchanged
efficiency to be competitive.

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
| [faa2f2a4](https://github.com/Layr-Labs/tpow.fast/pull/1018) | 1301.337 | 6962.050 | 1410.61 | 367.60 | 0.3005 |
| [29a71eb5](https://github.com/Layr-Labs/tpow.fast/pull/1020) | 1300.039 | 6969.003 | 1405.54 | 368.53 | 0.3074 |
| [ba0bb81c](https://github.com/Layr-Labs/tpow.fast/pull/1022) | 1300.804 | 6964.904 | 1405.34 | 368.29 | 0.3723 |

LotorSec’s PR 1018 grouped four strips.
PR 1020 kept the same closing publication
with the ordinary 512 KiB stride. I diffed
their top-level sources and checked both sets
of official trials. The 6.954 ms difference
is small relative to the spread within each
run. The later PR 1022 kept a four-strip
layout and dropped the joint release. I
verified that run as well. I used [dadon’s PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
as a control, with the CUDA 12 mask fallback
from [PR 991](onlineeightresult.md).

## Indexing

Let c be the output strip in 0 through 15
and p be the panel in 0 through 31. The old
panel index was 16p + c and the new one is
32c + p. Inverting the new index requires
only a quotient and remainder by 32.
All 512 positions are distinct and the
last panel ends at byte 16777216, exclusive.

The packer rounds its weight row down to
the first row of the strip. The ten reader
expressions already have that aligned row.
They call the same address function as the
packer. The XOR within each panel, the pairs
that survive a turn, the shared addresses,
the transfer size and the cluster routing
are unchanged. Both the sequential path
and the two online pairs use the new order.
The embedding and projection layouts are
unchanged.

## Selecting the layout

I compiled reduced CUDA 13 variants with
one, two, four and eight strips per group
and one panel at a time. For two, four and
eight strips I also tested two neighboring
panels together. The one-strip version had
the shortest primary opening body in this
set at 4352 slots. Its closing body used
166 registers with no stack. The first
full build exposed a 16-byte stack frame on
both toolkits in the separate 4 by 4 worker
used without the online opening. Reducing
its early bias loads from four pairs to two
left that frame in place.

I kept the original bias count. Instead I
used the known aligned row at all readers
and a mask in the packer. The address
is that aligned row times 4096 plus the
panel times 32768.

## Checks

Both full builds now have zero stack and
local bytes. Relative to PR 982 the CUDA
13.4.92 build changed 22 of 57 bodies.
The primary online opening shrank from
4360 to 4328 instruction slots and the
primary closing worker from 3256 to 3248.
They retained 158 and 166 registers.
On each compiler I checked four compiled
publication sites and caught sixteen errors.

I replaced the ten calls in a copy of the
source with the original expressions and
recovered the control CUDA file byte for
byte. I did the same with the header.
All eight other source files matched.
I compiled the ten reader expressions in
a host test with fixed and alternating
issuers. They passed 40960 address checks.

For each of the 32, 64 and 128 byte
swizzles I wrote every byte of a complete
matrix using the candidate vector addresses.
An independent inverse checked 16777216
positions, including the row, the packed
channel, alignment and exact coverage.
The active width is 32. I enumerated all
even starting phases, both panel directions,
all strips and ten consecutive visits.
For each width I checked 309248 requests
and 18432 retained uses. The test detected
all eight injected faults.

The schedule, host, address and event tests
generated the exact same sources I used for
the six-band control. These tests cover
synchronization and activations. I checked
the new weight locations separately above.

The physical replay matched 3402324 rows,
54447552 publications, 54437184 receipts
and 5225969664 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

The independent small pair
model covered 202752 cases and detected five
errors. I checked 73101 admission cases.

The host simulator covered 1290813 calls, including
391911 online starts and 445630 replays. The
address replay checked 56111616 hidden tiles,
1795571712 panel reads and all 1026432 projections
and deferred readbacks in a full batch. The two
tests caught four and ten injected errors.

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
