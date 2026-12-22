# Four commits at the L4 handoff with the original slot lifetimes

## Hypothesis

I tested the grouping of the last eight
matrix operations in the main L4 worker
of [PR 1066](lastfourresult.md). It used
the first four operations to occupy the
tensor core while waiting for the short
projection in the third warpgroup. I split
each commit in two to match the scheduling
in [PR 1058](https://github.com/Layr-Labs/tpow.fast/pull/1058).
The target is 30 to 60 cycles per visit,
about 2 to 4 ms per trial. Four groups
could add issue overhead or increase
contention at the group limit.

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
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [6e9f2f4a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50985247328) | 1303.817 | 6948.810 | 1417.09 | 367.42 | 0.6989 |
| [fc442189](https://github.com/Layr-Labs/tpow.fast/actions/runs/50989024849) | 1300.667 | 6965.636 | 1400.47 | 368.52 | 0.2548 |

I checked all ten source files and recomputed
the rates for both controls.
PR 1052 measured 1309.123, 1304.340, 1300.011,
1303.817 and 1302.274. PR 1058 measured 1300.667,
1298.218, 1301.034, 1300.517 and 1301.531 TOPS.
PR 1058 reports a 1.20 TOPS gain from the
hold over split copies in seven private
comparisons. I could verify only the public run.

I verified the 436 files of PR 1066. Its
two commits per final step measured
1298.860 TOPS. I reverted the intervening
[transfer order](betweenweightsresult.md)
after it measured 1298.121 TOPS. I kept
the original 65-grid layout with the
single 32-count handoff and 8 KiB repair.
The 64-grid test in [PR 1073](fullrowstrideresult.md)
measured 1298.807 TOPS. I checked all 439
files and the five rates before returning
to the 65-grid layout.

## Handoff

In the primary closing worker the first
warpgroup commits two groups of two matrix
operations at step 15 and waits on barrier
eight before issuing two more groups.
The third warpgroup signals that barrier
after completing all eight short projection
operations. The second warpgroup still
waits at barrier four for the third to
issue the last wide operation.

The third warpgroup carries step 14 into
the last step. Its first wait permits four
groups to remain, retiring step 14 before
it returns slot zero. Its next wait permits
two groups, retiring all four operations
on the second activation panel. Only then
can it replace its own 8 KiB region of that
panel with the projection weights. The
wait for zero groups precedes quantization.
The same three warpgroups must return
slot one before its next use.

## Checks

I compiled three variants. Splitting both
commits is the closest test of PR 1058's
four groups. The other versions split
only one of the two commits.

On both toolkits only one of 57 native
bodies changed. I compared the raw bytes.
Exactly four bytes changed in that kernel,
one per instruction. Two mark the ends of
groups at operations two and six. The
other two change the outstanding limits
from 2 and 1 to 4 and 2. CUDA 13 still
uses 163 registers and 3128 slots there.
CUDA 12 uses 160 registers and 2784 slots.
No body used stack or local memory.

I enumerated 40 completion sequences of
the original group queue and 534 of the new
queue. The earliest retirement boundaries
are operations 8, 12 and 16 counting both
steps. All 63 alternative pairs of limits
from zero through seven failed to match
at least one earliest boundary. This models
ordered group retirement without claiming
that the chip realizes every sequence.

On each toolkit I detected 22 changes to
the four instructions plus 36 separate
changes to the waits, commits, hold and
release sequence. I checked eight
publication sites and caught 32 mutations
per build. The reset and reduction replay
caught 144 changes on each toolkit and the
CUDA 13 accumulator and bias replay caught
all 264 injected defects.

I extracted all six transfer loops. In a
host replay, 49152 issued slices led to
172032 delivered slices at 43008 receiving
blocks across 22528 sender cases. All
12 defects were detected. The route replay
covered 405504 cases and caught eight faults.
The supplemental test replayed 2172032
closing block visits and 34752512 stages,
including the projection overwrite and
the next X repair. It caught 16 faults.

The graph includes an additional edge on
each of 1065280 regular L4 visits at 65
grids. I checked the order on both sides
of the handoff and injected three new
cycles, including a wait for a later visit.

The small pair test caught five errors
across 202752 cases. I checked 73101
admission cases. The host simulator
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
30 injected errors at one grid. The clean
graphs drained at one, eight and 65 grids.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1493398608 | 3294336 |
| Closing | 845041600 | 1481570714 | 3207996 |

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

I also repeated the 512-output check with
sixteen explicit partial sums per final dot
product, starting each at 0x2c000. I verified
the accumulated displacement before applying
the corresponding bias correction, including
the wrap in unsigned 32-bit arithmetic.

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
