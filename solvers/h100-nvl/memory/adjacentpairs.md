# Place both weight panels of a step together within each group of four strips

## Hypothesis

Each 4 by 4 cluster can bring in two 32 KiB
weight panels per strip on a full step. Can
we keep both panels of every strip contiguous
while also grouping simultaneous requests?
That may improve locality without changing
the number of copies or their cache policy.
The additional address work could outweigh
any benefit. I kept the six-band activation
layout, the original projection instruction
order and the 81-grid window of PR 982.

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

My [PR 1028](https://github.com/Layr-Labs/tpow.fast/pull/1028)
put every panel for one strip in a single MiB.
It reached 1300.468 TOPS. It kept the two
halves of a step adjacent but put simultaneous
strips a MiB apart.

| Request pattern | Between panels | Between nearby strips | Span for 4 strips in one step |
|---|---:|---:|---:|
| PR 982 | 512 KiB | 32 KiB | 640 KiB |
| PR 1018 | 128 KiB | 32 KiB | 256 KiB |
| PR 1028 | 32 KiB | 1024 KiB | 3136 KiB |
| This build | 32 KiB | 64 KiB | 256 KiB |

Span includes the last whole panel. These
are positions in the allocation. A smaller
span alone does not establish a lower cost
in cache or HBM.

## Indexing

Let c run from 0 to 15 and p from 0 to 31.
In units of 32 KiB the new address is

    128 * (c / 4) + 8 * (p / 2) + 2 * (c % 4) + p % 2

The divisions are integer. Bits 7 and 8 of
the result identify the group of four strips.
Bits 3 through 6 identify the step. Bits
1 and 2 identify a strip within the group.
Bit zero is the half of the step. All 512
panel numbers are distinct. A whole matrix
occupies exactly 16777216 bytes.

The first row of the strip equals 256 times c.
Multiplication by 4352 places two copies
of c in consecutive nibbles starting at byte
address bit 16. I keep bits 16, 17, 22 and 23.
All callers pass an aligned strip and the packer
uses the same function after removing the low
eight row bits. The internal swizzle is unchanged.

## Address selection and registers

I screened seven address expressions for
the packed panel number and four ways to
pass an even index and its half separately.
The latter option shortened the two primary
bodies but caused a spill in the 4 by 4
fallback opening kernel. I used the split
arguments on the routed CUDA 13 paths only.
For all other workers the two arguments form
a single panel number first. Both versions
are exact because the step starts on an even
panel and the half is zero or one.

In the full CUDA 13.4.92 build 35 of 57 bodies
match PR 982 byte for byte. The primary opening
falls from 4360 to 4328 instruction slots and
the primary closing grows from 3256 to 3280.
They keep 158 and 166 registers. Both builds
have zero stack and no spills. The CUDA 13
projection trace detected 264 mutations. On
both builds I checked four publication sites,
128 accumulator writes and sixteen projection
reductions. I detected sixteen faults in the
publications and 144 omissions in the writes
and reductions per build.

## Checks

I replaced the ten calls in a copy of the
source with the original expressions and
recovered the control CUDA file byte for
byte. I did the same with the header.
All eight other source files matched.
I compiled the ten reader expressions in
a host test with fixed and alternating
issuers. They passed 40960 address checks on each
of the two compiler branches.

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

| Pair at 81 grids | Slots | Edges | Ordered uses |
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
