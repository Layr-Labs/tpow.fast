# Combine adjacent output sums using a shared positive starting value

## Hypothesis

Each lane combines two adjacent outputs
in a single 64-bit addition. The number of
global reductions per lane falls from 16
to eight. A full batch of 823680 units
uses 3373793280 such additions. Each warp
still contributes the same 2048 bytes.
There are fewer instructions to issue and
the readers can omit a shuffle. Ten exposed
cycles saved per closing visit would be
about 0.65 ms per trial. Different hardware
throughput for paired additions might cost
more than this.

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
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [6dfa9dc2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50982800224) | 1302.843 | 6954.005 | 1411.82 | 367.28 | 0.9200 |
| [6e9f2f4a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50985247328) | 1303.817 | 6948.810 | 1417.09 | 367.42 | 0.6989 |

I verified the ten PR 1052 sources against
their archived hashes and recomputed its
five rates at 1309.123, 1304.340, 1300.011,
1303.817 and 1302.274 TOPS. I restored
its primary activation slices and returns
after [PR 1082](threepeersresult.md).
I kept the six-band overlap, 65-grid layout
and 8 KiB supplemental repair.

[My PR 996](pairedoutputsresult.md) scored
1300.219 TOPS. It added 2^27 to the lower
word after the matrix operations, then
reversed a bit in each affected output.
I used [PR 993](https://github.com/Layr-Labs/tpow.fast/pull/993)
and the PR 1052 starting value of 0x2c000
as a starting point for removing both of
those operations. I added 2^22 to the start
of every projection accumulator. The normal
bias fold now covers both halves equally.

## Carry bound

A partial spans 256 signed byte products.
Its magnitude is at most 4194304. Starting
at 4374528 gives a range of 180224 through
8568832. Each output receives sixteen
contributions. Every prefix in any order
fits within 137101312, well below 2^32.
Both sums remain nonnegative, so a carry
cannot reach the second output. Each
64-bit location starts at zero as before.
All writers use the same width.

I kept the nonzero initial accumulator in
all eight matrix operations and subtracted
69992448 from each projection bias before
multiplication by the quantization constant.
This is sixteen times the new start. The
cancellation holds modulo 2^32 at every
bias value. I checked the separate and
combined model setup paths.

Within a warp, pair j of lane l occupies words
64j + 2l and 64j + 2l + 1. Four consecutive
words now correspond to four adjacent output
columns. For vector f within the unit, bits
1 through 4 give the output row. Bits 5 and 6
give the group of eight columns and bit zero
chooses its first or second half. Each reader
stores one packed word. This eliminates the
exchange between lanes eight apart. The input
to the existing digest is byte-identical.
The graph path, deferred path and direct
fallback use the same mapping.

## Checks

I replayed the writer, addresses and three
readers with independent signed reference
sums for 2000 shuffled units, including
extreme inputs and random biases. This
covered 8192000 additions and 3072000
output bytes. Both ends of the batch and
graph reader counts from 1 to 128 were
included. The test caught 16 mutations.

I compiled four placements of the resets
and kept the 48-word tail from PR 1052
on the primary path. It uses 163 registers
and 3032 instruction slots on CUDA 13, down
from 3040 slots. The graph reader lost ten
shuffles but grew by 24 slots. The fused
reader lost eight shuffles and 96 slots.
45 of 57 bodies matched. On CUDA 12 I used
the twofold opening unroll of PR 1059.
Neither build spilled.

I checked all eight projection writers on
each toolkit. Each had sixteen initial values,
eight accumulating matrix operations and
eight aligned paired reductions after the
wait. The tests caught 272 mutations in
those sequences per build, 136 in the main
reset and reduction order and 32 at the
publication sites. The CUDA 13 accumulator
and bias replay caught 264 more.

The physical route check compared the regular
and narrow groups with independent address
formulas in 405504 cases. It caught eight errors.
The supplemental test replayed 2172032
closing block visits and 34752512 stages,
including the projection overwrite and
the next X repair. It caught 16 faults.

I checked 73101 admission cases. The
small-pair replay covered 202752 cases
and caught five errors. The host simulator
covered 1290813 calls, including 391291
online starts and 445484 replays.
It caught four errors. The full-batch
address replay covered 36241920 hidden
tiles, 1159741440 panel reads and all
823680 projections and deferred readbacks.
It caught ten errors. The physical closing
replay covered 2197244 rows and 3374966784
panel reads over all 65 grid counts and
caught eleven errors.

The dependency check treats each publication
as one completed block, weighted by three
on the regular opening path. It detected
27 injected errors at one grid. The clean
graphs drained at one, eight and 65 grids.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1493398608 | 3294336 |
| Closing | 845041600 | 1480505434 | 3207996 |

I interpreted the vector operations as
ordinary loads and stores in the same
order. I ran both the direct layout and
the D4 readback with shuffled groups and
all eight orientations. I checked 1048576
positions and caught three errors. This
checks permutation use only. Both runs
matched 512 digests. I repeated those
comparisons with the paired output model
using all sixteen partials per dot and
varying the addition order. I also matched
eight standard cases, six activation
prefixes and three additional Rust digests.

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
