# Initialize 80 accumulators before the closing projection wait

## Hypothesis

I tested whether shifting 48 more accumulator
resets before the projection wait can shorten the
exposed tail of L4. The target is 5 to 10 ms over
a long trial. The risk is that inserting scalar
instructions between the matrix issues delays
the projection itself.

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

I restored the original opening after
[PR 1045](inputreceiptsresult.md). The base
here is [PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
plus the CUDA 12 mask fallback of
[PR 991](onlineeightresult.md).

Two recent submissions use 48 late resets.
I checked the public source and recomputed
the medians from the official measured trials.

| Source | Median TOPS | Best measured TOPS |
|---|---:|---:|
| [2c369035](https://github.com/Layr-Labs/tpow.fast/pull/1035) | 1296.810 | 1299.601 |
| [2787462e](https://github.com/Layr-Labs/tpow.fast/pull/1043) | 1299.485 | 1303.072 |
| [a06a97cf](https://github.com/Layr-Labs/tpow.fast/pull/1044) | 1300.829 | 1301.734 |

The 1309.120 rate discussed in PR 1043 for
2c369035 was the first warm-up. I used the
five measured rates for each run. These workers
changed many other choices. The source of PR
982 sets the main reset partition to 128 minus
32. Its native code has 32 resets before the
wait. Here I changed just that partition on
the routed CUDA 13 path. The earlier order of
reductions, bias reads, projection initialization,
weight layout and supplemental work remain.

## Reset coverage

The first loop now assigns indices 48 through
127. The source loop for reduction j initializes
j, 16+2j and 17+2j for j from zero to fifteen.
These sets partition all 128 destinations and
each receives the same offset. The reduced word
at lane l in warp w is 512w + 32j + l within
the row, unchanged for all 6144 words.

I extracted both loops, replacing the resets
with checked writes and the reduction with
an address check. In four template combinations
I replayed 1536 threads, 24576 reductions
and 196608 resets. A permutation of two pairs
of identical reset values passed the initial
coverage test. I added a check on the intermediate
state at each iteration and detected all nine
injected changes. This checks source order.
The compiler may reorder independent operations.

## Compiled schedule

I tried moving 48, 64, 80 and 96 resets
before the wait, as well as splitting the
matrix commits or adding synchronization.
I retained the simple 80 case. Asking for
96 only moved 80 before the wait and delayed
the first reduction further.

I matched 56 of 57 bodies against PR 982 on
CUDA 13.4.92. Both main closing bodies have
3256 instruction slots and 166 registers.
The static positions below count from zero.

| Position | PR 982 | Candidate |
|---|---:|---:|
| First projection issue | 2930 | 2933 |
| Second projection issue | 2945 | 2982 |
| Eighth projection issue | 2957 | 3005 |
| Projection wait | 2959 | 3007 |
| First reduction | 2967 | 3015 |
| Last reduction | 2983 | 3031 |
| First branch after reductions | 3079 | 3079 |

The compiler placed 25 resets before the
first issue and 55 more before the wait.
I confirmed the sixteen reductions and
all 128 reset destinations, including that
no live result is overwritten before its
reduction. I detected 144 deleted instructions
on each compiler. CUDA 12.8.93 kept the old
32 early resets. Both builds had zero stack
and local bytes. I also traced 32 bias reads,
128 integer multiplies, 96 byte permutations
and eight projection issues. All 264 altered
operands or instructions were detected. On each
compiler four publication sites passed and
all sixteen damaged sequences were caught.

The host, address, physical and event graph
sources matched the original schedule checks
from [PR 1023](beforestaggerresult.md) byte
for byte. The physical replay matched 3402324 rows,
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
