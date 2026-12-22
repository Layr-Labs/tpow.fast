# Release WG0 before W5 on the four mapped weight layers

## Hypothesis

PR 1181 reached the highest median
among my runs up to PR 1211. PR
1198 had the better mean over the
last three trials. They have
different mapped weights, polling
intervals and bias lifetimes. I
isolated the earlier barrier ten
release on the former worker.
If it hides the W5 setup on both
layouts, the effect should survive
a change of the W4 descriptor.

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
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [3b5e231e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51098088202) | 1305.386 | 1408.18 | 366.63 | 0.3536 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [30727c02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51114688654) | 1305.306 | 1414.86 | 366.93 | 0.5529 |

I verified the repeat by 0xChqrles
in PR 1210. It has the same ten
source files as PR 1195, with WG2
releasing WG0 at epilogue entry.
The means of trials three through
five were 1306.876 and 1306.998
TOPS. My PR 1198 released WG0
before the W5 request and reached
1307.442 by this comparison.
Three early weight sources in PR
1209 reached 1307.292. My PR 1181
with the later release averaged
1305.835 despite the higher median.
The comparison motivates a test
on the same source. The clocks and
seeds differ.

PR 1197 by 0xChqrles kept the
linear closing weight copies of
PR 1195. I checked its one header
change against my PR 1185. It
adds a switch for my complete
sixteen-way assignment. The last
three trials averaged 1305.830
compared with 1306.988 in PR
1185. I retained the original
mutual exchanges.

In my PR 1212 all L4 bias words
were available through warp
shuffles. The last three trials
averaged 1303.360. I left the
direct and shared reads in place.

## Changes since PR 1181

Only tpow_solver.cu differs.
On CUDA 13 or later WG2 arrives
at barrier ten immediately after
its local join at barrier three.
It no longer waits for the W5
request, L4 drain, conversion,
W5 acquisition and head commit
to release WG0. The WG0 sync and
both other ordering gates remain.
All twelve warps still wait for
the W5 transfer before using it.

This keeps the four mapped weight
layers, the 512 ns producer retry,
the 516 full-bundle packets, the
saturating matrix instructions and
the original bias lifetimes from
PR 1181. The ten early L3 pairs
on the square worker keep eight
across visits. All six L4 early
pairs are reloaded on each visit.

## Safety

WG2 retires the first of its two
groups before barrier three. Only
this group reads the 8192 bytes
overwritten by W5. The remaining
panel occupies separate storage.
WG0 and WG1 read disjoint activation
slices and the two weight panels.
I checked the intersections in
16-byte units. The head retires
before the final return. The next
visit still needs all its credits
before reusing that stage.

I checked 45 schedules from zero
to 264 visits at one destination,
including the old position, both
early releases and the two earlier
barrier nine options. The graphs
had 111150 events, 168630 edges and
52450 order checks. I caught 51
negative cases in memory overlap,
ordering, acquisition and reuse.

I regenerated eleven checks for
coverage, address generation, D4,
the packed output and recovery.
They matched PR 1181 after path
normalization. Its opening graph,
credit and bias inputs matched as
well. I repeated the bias checks
over 50985664 visits, 2226624
transfers and 3263082496 word uses.
All eighteen faults were detected.

## Alternatives held back

On PR 1198 I also built three CUDA
13 versions that move the arrival
for WG1 at barrier four. They put
it before or just after WG0 passes
barrier nine or after the first
four of its eight operations at
step fourteen. I checked 36
schedules with 90480 events,
137088 edges and 56780 order
checks. There were 52 negative
tests for the graphs and memory
regions. All three kept 3776
slots and 168 registers. I also
built the second position on CUDA
12 and ran both host suites.

The PR 1210 note reports a large
penalty on SXM for earlier release
at barrier four. The authors did
not specify all issue positions.
I set those alternatives aside and
retained the original order for
this experiment.

## Native inspection

I checked both gates, the W5
request and acquisition, last L4
commits, projection and return in
CUDA 13.4.92. The barrier ten
arrival moved from slot 3423 to
3088. The W5 request moved from
3104 to 3105. The square closing
worker retained 3888 slots and
went from 168 to 167 registers.
There are no frames or spills.
All 1190 saturating matrix sites
and all 1936 mixes at opposite
parity remain. Five branches
still guard 42 early pair loads.
The other 63 bodies match PR
1181. On CUDA 12.8.93 all 64
bodies match, including the 24,
48 and 56 byte frames.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
