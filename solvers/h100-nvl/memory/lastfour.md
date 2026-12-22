# Send each weight panel in two transfers and hold the last four L4 instructions

## Hypothesis

I tested two changes from
[0xChqrles in PR 1058](https://github.com/Layr-Labs/tpow.fast/pull/1058)
on the 65-grid worker of
[dadon's PR 1052](https://github.com/Layr-Labs/tpow.fast/pull/1052).
Smaller weight requests could allow the
third group to finish its short projection
while the other groups keep the matrix
pipeline busy.

The target is 1 to 3 TOPS or about 5 to 16 ms
per trial. More requests can raise the issue
cost. A stall in the third group can now
delay the first group at the end of L4.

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

I restored PR 1052's separate opening receipts
after [PR 1062](sixteenthenresult.md).
I kept its weight placement, six shared bands,
supplemental traversal, 8 KiB X repair, opening
publication warp and CPU implementation.

## Transfer

Each W transfer in the paired kernels becomes
two adjacent requests of 16384 bytes. Both
use the same issuer, peer mask, policy and
transaction barrier. The expected byte count
is unchanged. The two slices never overlap.
An X panel still transfers at the original
granularity. The supplemental repair still
replaces just the 8192 bytes overwritten by
the projection.

## Handoff

In the primary closing worker the first
warpgroup commits four matrix operations at
step 15 and waits on barrier eight before
issuing the next four. The third group signals
that barrier after completing all eight short
projection operations. This is a one-way
signal. The third group can retire both of
its panels and launch the projection from
its own copy before the first group's last
four operations. All three groups still
participate in releasing the physical slot.

PR 1058 used four commits of two operations.
I kept the original two commits of four.
That preserves the waits for two and one
pending batches in the third group. The
existing barrier four still separates
the second and third groups. Barrier eight counts
256 threads. Barrier five serves the L3
publisher and barriers six and seven serve
slot release.

## Checks

I compiled three placements of the third
group's signal. I selected the one after
the projection wait to prevent a delayed
projection from competing with the remaining
wide operations. In the full CUDA 13.4.92
build the primary opening worker used 158
registers and 3848 instruction slots. The
primary closing worker used 163 registers
and 3128 slots. Its 128 reset instructions
include 76 before the final projection wait.

The CUDA 12.8.93 side worker initially
had an eight-byte frame. Of four remedies
I chose to unroll the L3 loop by two on
that compiler. The opening
loop also keeps the smaller CUDA 12 unroll
from [PR 1059](stripneighborsresult.md).
All 57 bodies have zero stack and local
bytes on both compilers.

I checked the two commits, final wait, signal
and slot releases against the generated
instructions on both builds. The checks
caught 28 defects each. I checked eight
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
