# Send one full panel per primary rank and release three peers per slot

## Hypothesis

One 24 KiB activation request can replace
two 12 KiB requests. I used the eight ranks
without a weight request for these panels.
On full reloads the 4 by 4 cluster now
issues sixteen requests in place of 24,
and sends 48 acknowledgments in place of
80. The cluster still requests 448 KiB.
If this saves two exposed cycles per stage
on both pairs the gain is around 4 ms per
trial. Longer individual copies or a slower
issuer could erase that gain.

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
1303.817 and 1302.274 TOPS. I kept
its 65-grid layout, six-band overlap, 8 KiB
repair and side store policy. I compared
my [PR 1078](evenrequestsresult.md), which
scored 1299.067 TOPS. It balanced the weight
issuers but still sent one activation slice
from every rank and used [five credits](fivearrivalsresult.md)
per rank. Here the same weight assignment
leaves exactly one activation sender in
each half of every row.

My [L3-only test](alternatepanelsresult.md)
used a different assignment. Here all four
primary layers alternate the roles and use
a single selected copy instruction.

## Routing

The slot assigned to W is the parity of the
two low rank bits. A sender in that slot
supplies a 32 KiB weight panel to its column
when the panel needs reloading. The row low
bit selects which panel. In the other slot
the sender supplies a complete X panel to
its row, selected by the high column bit.
During reuse the eight weight ranks skip
the copy. The activation senders and all
releases remain active. Each rank still
expects 48 KiB of X, 64 KiB of W on reloads
and the original bias bytes.

There are three remote suppliers per reader
and three readers per supplier besides the
local rank. In the W slot the supplier ranks
are found by XOR with 15 for W and with 6
and 10 for X. In the X slot they are 12
for X and 1 and 14 for W. Lanes 0 through
2 signal for slot 0 and lanes 3 through
5 for slot 1. I kept the 96-thread join
before signaling, so local reads have
also retired before the next overwrite.
The final projection still delays release
of the second slot until it is safe.

## Checks

I compiled separate copies and a single
instruction with a selected address, size,
destination, mask and cache hint. Selecting
all fields early introduced a 40-byte spill
in the closing pair. Keeping the selector
in a register at issue eliminated the spill.
The two changed CUDA 13 kernels used
158 and 165 registers, 3784 and 3040
instruction slots. All 55 other bodies
matched PR 1078. All 57 CUDA 12 bodies
matched. Neither build used stack or
local bytes.

I checked the compiled issuer table, four
barrier counts per kernel, both peer codes
and the size selection and packing at all
38 static multicast sites. The test detected
16 table mutations and 170 instruction faults.
The publication checks detected 32 faults
on each toolkit, the reset and reduction
checks 144 each and the CUDA 13 accumulator
and bias replay 264 more.

I decoded each role from independent logical
coordinates across 224 combinations of rank
and slot on each toolkit. I checked all 384
lane choices per case. The replay caught
12 faults on each. CUDA 12 retains the
earlier static assignment and the twofold
opening unroll from PR 1059.

I extracted all three sender branches and
replaced the GPU copies with recorded calls.
For all four layers and all four strip groups
I checked 69232640 rank decisions, including
4326784 held weights, 259623424 multicast
destinations and 276930560 operand positions
including reuses. The replay caught 16 faults.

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
| Opening | 873238080 | 1401146784 | 3294336 |
| Closing | 845041600 | 1391022250 | 3207996 |

I reproduced the vector access order in host
code, then exercised the D4 output paths with
shuffled quads and all eight orientations.
This checks permutation use only. The replay
covered 1048576 placements and caught three
faults. I matched 512 digests on both paths,
eight standard cases, six activation prefixes
and three additional Rust digests. I repeated
the 512 checks using sixteen explicit partial
sums starting at 0x2c000 per final dot product
and checked the compensating bias correction.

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
