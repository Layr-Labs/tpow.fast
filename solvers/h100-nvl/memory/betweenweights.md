# Issue the L4 activation between the two halves of the weight transfer

## Hypothesis

I tested the relative issue order in the
routed L4 step. Every active weight sender
was requesting X, then two 16 KiB W slices.
It now requests the lower W half, then X,
then the upper W half. The other senders
still request X alone. I want to give the
first half a head start on the longer W
transfer, keeping the three requests spread
across the two sources. Delaying X or adding
issue instructions could instead lengthen
a step. A saving of 20 to 60 cycles per
closing visit would be about 1 to 4 ms
over the full trial.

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

My [PR 1066](lastfourresult.md) combined
[PR 1058's split requests](https://github.com/Layr-Labs/tpow.fast/pull/1058)
with the 65-grid layout in
[dadon's PR 1052](https://github.com/Layr-Labs/tpow.fast/pull/1052).
I checked the source manifests and measured
rates of both public entries. The original
65-grid transfer was one 32 KiB request for
each weight panel and one 12 KiB request
for each activation slice on the primary
four-by-four path.

I checked the [PR 1066 run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50993345261)
against all 436 files and recomputed
1297.180, 1298.930, 1300.375, 1298.860 and
1298.613 TOPS. Its median was 26.519 ms
slower than PR 1052. I use it as an
experimental control to isolate the order
of the L4 transfers. There is no evidence
yet of an improvement from the split
copies on the 65-grid layout.

## Order and reuse

In a four-by-four cluster, a sender with row
r and column c sends a W half when the
weight is needed and the high bit of r
equals the stage slot. The low bit picks
which 32 KiB panel in that slot. Each half
visits all four members of the column.
The original X copy fans out to a row.
The two W instructions carry the same
predicate and complete into the same local
offset in each destination block as before.

The barrier still expects 49152 activation
bytes, an additional 65536 weight bytes on
a reload, and the original bias contribution
when needed. Steps zero and one on all
subsequent visits retain both W panels.
The projection still overwrites only the
last 8192 bytes of the second X panel. The
two side paths and the entire opening pair
keep their previous issue order.

## Checks

I compiled alternate orderings including
sending both halves first, alternating the
first half by row and issuing X between
the halves in all three loops. The last
option increased the main L12 body from
3848 to 4096 slots and the main closing
body from 3128 to 3304. I chose a change
confined to L4 on CUDA 13.4.92. The routed
closing body grew from 3128 to 3160 slots
and went from 163 to 162 registers. All other CUDA 13
bodies and all 57 CUDA 12.8.93 bodies match
PR 1066 byte for byte. All 57 kernels on
each compiler use zero stack and local
bytes.

I extracted both weight copies and replayed
the route, slot, mask, byte offsets and
request order across 1065280 regular L4
visits, 17044480 stages, 14914048 weight
sends and 59656192 received slices. Each
turn after the first reused the expected four W panels.
The test caught 14 faults. I checked the
order and branches at all five static sites
in the CUDA 13 build and caught 35 damaged
sequences.

The graph, closing, host, small pair and
address checks use the same dependencies as
PR 1066. I compared the generated test code
before reusing the long traces.

I checked the two commits, final wait, signal
and slot releases against the generated
instructions on both builds. The checks
caught 28 defects each. I checked eight
publication sites and caught 32 mutations
per build. The reset and reduction replay
caught 144 changes on each toolkit and the
CUDA 13 accumulator and bias replay caught
all 264 injected defects.

The route replay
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
