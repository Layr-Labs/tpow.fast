# Share twelve bands in the opening ring with the deferred warp one publication

## Hypothesis

The first pair uses the two-sweep
input and delayed publication by
warp one. It now has a different
arrival schedule from the older
tests of compact Y1 buffers. If
L1 has at least two steps of
slack and the smaller ring keeps
the next set of panels in L2,
we could cut the stalls on L2
input reads. Saving 56 cycles
in 17160 visits at 1410 MHz
would save about 0.68 ms per
17160-visit launch. This is
a timing budget for the change.

## Controls

I read the top-level sources and
checked the five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [b513db2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51116167156) | 1305.432 | 1411.01 | 366.84 | 0.6379 |
| [e188a0f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51117641749) | 1294.661 | 1421.76 | 369.07 | 0.4307 |

The last three trials of PR 1198
averaged 1307.442 TOPS. I kept its
early release, linear closing
weights and original Y3 page pair.
PR 1209 had a higher median and
a later mean of 1307.292. PR 1213
combined the earlier release
with the PR 1181 mapped closing
weights and averaged 1304.478
in the last three trials.

PR 1214 delayed the return of
the closing ring from step ten
to twelve. It cost 12.742 TOPS
despite saving 384 KiB. I did
not carry it forward. Here the
opening return moves from step
eight to ten and has four more
steps before the end of the visit.

## Geometry

Only schedule.cuh differs from
PR 1198. I moved kY1Prefix from
ten to twelve, added compile time
checks on its range and parity,
and corrected a stale comment
about the closing ring.

For a pair of rows the two
views of 32 panels each overlap
by 24 panels. Each panel spans
49152 bytes with two 12288 byte
slices per row. The second row
pair starts 40 panels after the
first. Across both pairs the
span falls from 4325376 bytes
to 3932160. The allocation,
supplemental input and Y2
output stay unchanged.

## Dependencies

On even visits L2 starts at the
higher address and reads bands
0 through 15 in order. The first
twelve share the lower end of
that view with the preceding or
following odd visit. On odd visits
L2 starts at the lower address
and reads pairs of bands in the
order 14, 15, 12, 13 down to
0, 1. Its first twelve share
the upper end of the view.

The elected issuer has requested
step eleven when it commits step
ten. It checks slot one at phase
one for the completion of step
eleven. Then it returns one credit
to the row. The sixteen consumer
returns combine with the 48
producer publications to let
L1 overwrite the intersection.
All remaining reads are private
to the current view. I kept
the readiness check by warp one,
the publisher wait on the issuer
and both supplemental returns.

## Tests

I ran a separate overwrite model
with the first writer using the
entire intersection as soon as
the last credit arrived. I checked
the row, column, visit, offset,
issue order, dependency and
turn steps against independent
indexing at 12 KiB granularity
for 8, 10, 12 and 14 bands.

Each layout covered 17160 visits,
1098240 per-block returns and
4392960 half reads. Of these
549120 were at steps zero and
fifteen. The twelve-band case
had 3294528 overwritten halves.
Ten injected faults per layout
were caught. A separate address
test checked 17308160 activation
half-panels and 65536 opening
weight vectors.

I regenerated the opening graph
for the new return. I checked
34, 37, 263, 264, 265, 528, 1056,
2112 and 17160 visits. The last
case covered 873238080 events,
1495594960 edges and 3294528
order checks. No cycles or
mismatched credits. The negative
tests caught 30 altered cases
across the two exchanges. The
coverage, host, walk, dirty
buffer, credit, bias and D4 tests
matched the controls after path
normalization.

## Native inspection

On CUDA 13.4.92 only the three
opening bodies differ, including
the side kernel that also handles
embedding. The square worker has
164 registers, 113 phase checks
and 46 bulk or tensor copies.
For 8, 10, 12 and 14 bands its
slot counts are 4664, 4664, 4672
and 4672. I checked the second
slot phase test before the release
in all three bodies. All 1190 plain
matrix sites and all 1936 mixes at
opposite parity remain. No spills
or frames.

On CUDA 12.8.93, 60 of 63 bodies
match the parent. The 24 byte
opening frame and 56 byte closing
frame remain. The square opening
body goes from 3632 to 3656 slots.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
