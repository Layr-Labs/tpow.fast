# Measure paired weight transfers in the closing clusters

## Hypothesis

I tested placement only on L3 and L4. The
closing pair includes the projection. It uses
a different mix of tensor operations, loads
and stores from L1 and L2. Shortening a
critical transfer on that pair could reduce
the time spent waiting for input. Saving
one hundred cycles per closing visit at
1.3 GHz would recover around 6.5 ms.
The address calculation or an unfavorable
choice of order could offset that.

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
1303.817 and 1302.274 TOPS. I started
from [PR 1084](positivepairsresult.md).
Its median was 1303.127 TOPS with a spread
of 0.4804%, 1413.65 MHz and 366.95 W.
It kept the PR 1052 six-band overlap, 65
grids and 8 KiB supplemental repair. The
paired projection and all three readers
are unchanged. Sixteen contributions of
at most 8568832 per word sum to at most
137101312, so neither half can carry into
the next one.

I returned to that parent to isolate the
closing layout. My [PR 1096](mixedvisitsresult.md)
changed the short-bundle path and measured
1303.546 TOPS at 1413.65 MHz and 366.59 W
with 0.3760% spread. I kept its separately
verified source and results.

I adapted the five-dimensional weight boxes
from [PR 1087](https://github.com/Layr-Labs/tpow.fast/pull/1087),
whose ten sources I checked against the
benchmark archive. That run achieved 1302.385
TOPS. I checked my [PR 1093](secondmapresult.md)
against all 448 files and recomputed its
1303.019 TOPS median. Both pairs used the
new layout in that test and setup used
single-block transfers. The timing figures
include other changes in each case.

## Setup

After the usual repack, I reuse 32 MiB of
scratch for W4 and W3 in that order. Each
strip has a 32 KiB panel in every K position.
Each transfer takes eight 4 KiB pieces. The
box walks bits 14, 16 and 18. The four strip
bits choose bits 12, 13, 15 and 17. Bit 19
selects a layer given the strip parity and a
single order bit per two adjacent panels.

Setup uses dummy weights and the same seven
16-block clusters and column masks as the
regular pair. Two issuers each send 32768
bytes to all four members of the column.
I alternate issuers every two repetitions.
Thread zero in each block expects
65536 bytes before the cluster barrier.
It then times the two-panel load and wait.
The next barrier protects the next transfer.
Each order goes first four times in the
eight scored comparisons per block and page.
I drop the first four comparisons. A tie in
the sum of the signed votes retains order
zero. This is a choice between equivalent
copies. The solver uses no timing results
from the actual seed.

## Checks

I replayed 301056 block samples across seven
cluster rotations. Each receiver saw both
panels once. I checked 65536 possible choice
masks, swapped timings, ties and all 201326592
bytes of six remaps. The test rejected 24
faults. The timing replay models addresses,
masks and votes only. The official runner
has to establish the effect on performance.

On CUDA 13.4.92, 54 of 57 parent bodies
matched exactly. The primary closing body
grew from 3032 to 3152 slots and from 163
to 164 registers. The setup and repack
kernels used 16 registers each. On CUDA
12.8.93 I kept the original transfers and
all 57 bodies matched. Both toolkits
produced 59 bodies without spills.

I replayed 2000 shuffled units, including
the ends of the batch and every graph
reader count from 1 to 128. All 8192000
paired additions agreed with independent
signed sums. The test detected 16 faults.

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
It caught four errors. The address
replay covered 36241920 hidden tiles and
1159741440 panel reads. I regenerated the
address, host, physical closing and dependency
checks and matched their PR 1052 programs
byte for byte. That replay caught 10 address
errors and 11 physical closing errors. Both
dependency graphs drained at one, eight and
65 grids and detected 27 injected errors.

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
I then split the 512 outputs into eight
groups of 64. Each group used a separate
mask on the new closing layout. The same
512 outputs matched. I repeated this on
PRs 1091 and 1093 to correct an earlier
single-mask test.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 59 bodies.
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
