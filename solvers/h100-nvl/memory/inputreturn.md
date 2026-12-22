# Return opening inputs after the last copy in each half

## Hypothesis

The elected transfer lane currently waits
for the next copy twice during the opening
and then returns the input to the producer.
I moved those returns to another warp that
already waits for both copies. This should
free the transfer lane to poll for the next
input earlier and reduce duplicate waiting.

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

I retained the six bands, 65 grids and
8 KiB repair of dadon's PR 1052. My
[PR 1084](positivepairsresult.md) combined
that with eight positive paired additions.
My [PR 1096](mixedvisitsresult.md) then
applied a single 48-unit schedule to mixed
bundles, following the visit size in
dadon's PR 1090. Its median reached
1303.546 TOPS over 6950.254 ms, with a
0.3760% spread at 1413.65 MHz and 366.59 W.

I checked the ten top-level sources of
[0xChqrles PR 1097](https://github.com/Layr-Labs/tpow.fast/pull/1097)
against its archive and recomputed its
1302.374 TOPS median. The opening kernel
study there reports 14 gains in 15 local
pairs with two changes, moving the input
return and moving the Y1 publication.
PR 1096 already uses warp four for Y1.
I kept that placement.

The [PR 1100](weightspansresult.md) split
and [PR 1102](projectionturnresult.md)
handoff did not beat PR 1096. I restored
its whole weight transfers and closing
schedule for this test.

## Ordering

The producer alternates two channel halves
for a row pair. It waits for 32 reader votes
before filling the same half again. The
readers wait for two writers on each half.

In stages 6 and 14 the elected lane of warp
zero still polls the next half. It keeps
its stage 15 readiness wait in stage 14
because that lane skips it in stage 15.
Warp one takes the ordinary stage waits
in 7 and 15. Its elected lane posts the
current return after the eight matrix
operations have been issued. Those operations
read shared storage. Only the global source
is being returned. Releasing shared storage
still requires the original completion waits.

On the split build I compared returning
from warp one at 6 and 14 with returning
at 7 and 15. The former needed 3912 slots
and 110 phase checks. The latter needed
3848 and 104. I tested warps two and five
in isolated builds. All used 158 registers.

## Checks

I compiled the new branch into a host
test with independent expected positions.
I rotated the elected lane and checked
all lanes at the first and last visit
of five bundle lengths. At full size I
checked 2196480 returns and 2196416 polls.
All 68640 counters had 32 votes. Across
both roles the test ran 437452800 cases
and caught twelve injected errors.

On CUDA 13.4.92, 56 of 57 bodies matched
PR 1096. The two versions each used 3744
slots and 158 registers. There were 104
phase checks instead of 107, with the
same five global reductions. I checked
the elected lane predicate, both ready
waits, address arithmetic and publication
order in the disassembly. The test caught
54 individual instruction omissions.
CUDA 12.8.93 matched all 57 bodies.
Neither build spilled.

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
and caught five errors. The next three schedule
checks are from PR 1096. I regenerated
and matched the three simulator sources. The host simulator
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
30 injected errors at one grid, including
three cycles in the input ring. Clean replays
drained at 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1489005648 | 3294336 |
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
