# Keep four full batches with 78 grids and five extra closing visits

## Hypothesis

I tested whether shortening the two largest
buffers together by 2.393 GiB could reduce
address translation stalls or memory traffic
without increasing the number of large launches.
The target saving over PR 982 is 8.615 ms,
about 2.15 ms per large batch if the last part
of the trial takes the same time. Neither the
boundary nor the cost is established for this
board. The different lengths of the final
batches also affect the result.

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
by 0xChqrles report lower rates at 82 and
96 grids on an earlier implementation. The
submitted code used 36 grids. My own
[41-grid run](fortyoneresult.md) scored
1298.939 TOPS and doubled the number of large
batches. I retained the online start of
[PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
and the CUDA 12 mask fallback of
[PR 991](onlineeightresult.md). I restored
the original weights after [PR 1040](adjacentpairsresult.md).

## Batch geometry

I changed TPOW_LAYER_BATCH_K to 78 and the
lower bound for moving five closing visits
to 78. There are 12672 units per grid. Each
activation grid occupies 830472192 bytes.
At 78 grids the ring holds 79 slots and the
partial sums cover 988416 units.

| Grids | Ring bytes | Partial bytes | Combined GiB |
|---:|---:|---:|---:|
| 81 | 68098719744 | 2102132736 | 65.379639 |
| 78 | 65607303168 | 2024275968 | 62.986816 |

The opening uses at most 20592 visits with
20608 words between rows. The closing uses
19973 visits per regular worker. The side
pair executes 19808 visits for 2476 strips.
Four times 19973 plus 2476 covers 82368
strips, each with sixteen output tiles.
Even a single grid leaves twelve side strips.

At 4194304 units four full batches process
3953664 units. The remainder starts at
240640 before accounting for concurrent
CPU work. At 2000 completed CPU units, for
example, reserving 6096 units still allows
18 grids of 12672 units. The join checks
the actual CPU count. All sizes retain the
same reservation, fallback, join and output
ordering rules.

## Checks

I compared all 57 CUDA 13.4.92 kernel bodies
with PR 982. Of those, 48 match byte for byte.
The other nine differ in 28 instructions.
Fifteen use the new stride and thirteen use
the new admission offset. Restoring any one
change broke the expected counts in all
28 cases. Registers and instruction counts
matched. Both compiler versions had zero
stack and local bytes. On each I checked
four publication sites, caught sixteen
altered sequences and detected all 144
faults in the panel issue checks.

The physical replay covered 3156504 rows,
50514048 publications, 50504064 receipts
and 4848390144 panel reads. All eleven
injected errors were detected. The event
graph caught all 27 damaged cases and
drained at one, eight and 78 grids.

| Pair at 78 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1047885632 | 1792078640 | 3953280 |
| Closing | 1013999104 | 1776593370 | 3849468 |

An independent pair model covered 202752
cases and detected five errors. I checked
73101 admission cases. The host simulator
covered 1337997 calls including 405091
online starts and 464042 replays. The
address replay covered all grid counts
from one to 78, including 52056576 hidden
tiles and 1665810432 panel reads. In a
full batch it checked 988416 projections
and deferred readbacks. The two tests
caught four and ten injected errors.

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
