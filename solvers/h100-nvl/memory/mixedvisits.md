# Keep the pipeline running across the last partial grid

## Hypothesis

I extended the split pipeline to finish a
bundle of any length that gives the side
pair work. The previous mixed path ran the
last partial grid separately in each of
four layers. Removing those launches and
their standalone embedding can trim the
time left after the last CPU join. The
effect is limited to the end of a run.
Padding changes by at most 107 units and
there is no change to the host split policy.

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

I checked dadon's [PR 1090](https://github.com/Layr-Labs/tpow.fast/pull/1090)
against all ten top-level file hashes in
its archive. Its median was 1302.359 TOPS
at 1410.81 MHz and 367.22 W, with 0.4425%
spread. I used the same 48-unit granularity.
That entry also changes the CPU kernels
and layout of the side pairs. Those changes
are absent here.

## Work split

Let T be the ceiling of the valid length
divided by 48. Each visit produces four
192-row tiles. In the closing pair, set
P to floor(107 T / 3564). Give the regular
blocks T - P visits and the supplemental
blocks 32 P visits. Eight side visits
cover one row tile. Thus the intervals
[0, 4(T-P)) and [4(T-P), 4T) cover every
row once.

At T = 264 g the side allocation becomes
8 g - ceil(6 g / 81) packets. The source
checks the identity at every supported
whole grid count. On the full 65 grids
the lengths stay 16645 and 16480.
The old low-byte reconstruction no longer
works between grid boundaries. I passed the
second length in the unused grid-count
parameter. Below 34 visits no packet would
fit and I kept the standalone path. Prefilled
grids retain the earlier redistribution.

I kept the guard on deferring output to
a later full bundle. Recovery can replay
an admitted descriptor with the standalone
schedule, whose last step covers 96 or
108 units. The descriptor and the digest
launch always clear the larger extent.
Only the valid prefix is read or emitted.

## Checks

I tested all 823680 positive bundle lengths
with and without the pipeline. This covered
17127 different active visit counts. The
standalone path needed a larger clearing
range at 574080 lengths and a smaller one
at 149760. They agreed at 99840 lengths.
I checked the last three digest blocks,
including a block that only clears padding.
The tests caught eleven errors.

On CUDA 13.4.92 and 12.8.93, 56 of 57 bodies
matched PR 1084. Only the closing side pair
changed. It used 163 registers and 4664
instruction slots on CUDA 13 and 168 and
3568 on CUDA 12. Neither build spilled.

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
replay included every whole grid count and
500 partial cases. It covered 52730816
hidden tiles, 1687386112 panel reads and all
823680 projections and deferred readbacks.
It caught ten errors. The physical closing
replay covered 2197244 rows and 3374966784
panel reads over all 65 grid counts and
caught eleven errors.

The dependency check treats each publication
as one completed block, weighted by three
on the regular opening path. It detected
27 injected errors at one grid. Clean replays
drained at 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.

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
