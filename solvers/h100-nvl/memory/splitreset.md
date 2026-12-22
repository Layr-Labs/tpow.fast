# Delay projection resets with split weights and an earlier handoff

## Hypothesis

I tested whether the timing of the final
register resets matters more when the last
projection gets the tensor cores earlier.
Saving 40 cycles per visit at 1.3 GHz would
recover about 2.6 ms per trial.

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
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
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

I adapted the joint schedule in
[0xChqrles PR 1097](https://github.com/Layr-Labs/tpow.fast/pull/1097).
Its round four notes report two groups
of paired comparisons against PR 982.
Across 17 pairs the split transfers and
handoff gained 2.21 TOPS on average.
Across 15 more they gained 1.79. The
additional opening change was inconclusive
on replication. Its final GPU code splits
all 32 KiB weights in two.

My [PR 1100](weightspansresult.md) tested
two spans alone at 1302.351 TOPS.
[PR 1102](projectionturnresult.md) added
the handoff at 1298.809 TOPS. My
[PR 1113](jointissuerresult.md) tested
the opening change alone at 1300.294.
I kept the PR 1102 handoff, added the
opening change and applied the delayed
resets in [PR 1130](resetorderresult.md).

## Order

Each issuer sends two adjacent 16 KiB
spans to the same receivers. On CUDA 13
the opening returns inputs through warp
one. Warp zero polls and takes its own
stage 15 wait. Warp one also posts three
votes after all 384 lanes reach the gate.
The closing publication stays on warp four.

In the CUDA 13 regular closing pair I
commit the last L4 stage in four pairs.
Warpgroup zero waits on barrier 8 after
the second pair. Warpgroup one keeps
the previous stagger on barrier 4.

Warpgroup two waits until at most four
groups remain before releasing the slot
for stage 14. It then waits for all but
the final pair before writing the 8 KiB
projection panel over its own slice of X.
This leaves the other groups' X slices
intact. The zero wait before quantization
and the zero wait after projection remain.
Warpgroup two arrives on barrier 8 only
after the latter wait.

Each side contributes 128 threads. The
slot for stage 15 cannot be reused until
all three groups release it. This requires
warpgroup zero to pass the new barrier.
The next stage using that slot precedes
the next projection. I checked this chain
for all 1065280 regular closing visits
at full length, including every adjacent
pair of visits.

## Checks

I ran the credit and transfer tests from
PR 1113 and PR 1100 after regenerating
and matching their source. All 468910080
credit cases passed with 18 faults caught.
I matched 14155776 lines and 663552 completion
orders over 27648 receiving visits. The
six site checks caught 48 faults.

Against PR 1102, CUDA 13.4.92 changed
three opening kernels and one closing
kernel. The regular opening went from
3848 slots to 3904 at 158 registers. The
closing stayed at 3120 and 163. Its only
changes were within 56 instructions.
The first dependent reset moved from
offset 7 to 40. I traced the waits and
caught 70 mutations, plus 47 omissions
in the handoff check. CUDA 12.8.93 kept
56 bodies identical. Its first dependent
reset moved from 9 to 41. I caught 57
mutations there. Neither build spilled.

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
and caught five errors. I regenerated and
matched four schedule simulator sources
from PR 1096. The host simulator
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
34 injected errors at one grid. Clean replays
drained at 34, 35, 66, 67, 199, 263, 264,
265, 511, 838, 2112 and 17160 visits.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1493398608 | 3294336 |
| Closing | 845041600 | 1481570714 | 3207996 |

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
