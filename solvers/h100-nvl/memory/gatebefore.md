# Release the last L4 group before requesting the projection weights

## Hypothesis

In the promoted worker, WG0 waits
for WG2 to commit its entire head
batch before it issues the last L4
step. In PR 1195 it waits for WG2
to finish both panels of step 15.
The reader of the second panel does
not need to finish before WG0 starts.
I move the release to just after WG2
has consumed the upper panel. This
may hide the last part of the second
panel and the setup of the W5 copy.

## Measured controls

I compared the top-level sources and
checked the five rates independently
from each H100 NVL archive. The runs
used driver 595.112.07, CUDA 13.4
and the 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [01b5e641](https://github.com/Layr-Labs/tpow.fast/actions/runs/51097333433) | 1290.755 | 1405.54 | 369.75 | 0.5830 |

The official median is the criterion.
As a second comparison I used the mean
of trials three through five from
0xChqrles in PR 1191, without a clock
or temperature adjustment.

| PR | First warmup s | Mean of last three TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1191 | 6.889 | 1304.733 |
| 1195 | 6.884 | 1306.998 |
| 1196 | 6.933 | 1290.445 |

PR 1195 gained 0.192 on the median
and 1.119 on the later mean over
PR 1177. This is worth testing at a
second point in the schedule. The
difference is too small to infer a
reliable gain from one run. PR 1196
lost 16.259 TOPS to PR 1185. I kept
the original deferred row protocol.

## Change since PR 1177

Only tpow_solver.cu differs. I adapted
the earlier barrier ten arrival from
PR 1195 to the square L4 worker on
CUDA 13 or later. I use the existing
branch for WG2. The release follows
wait group one and the 128-thread
join at barrier three. It precedes
the W5 transfer. The 128 threads in
WG0 still meet the 128 senders at
barrier ten. Gates four and nine
are unchanged. I retained PR 1177's
weight order and plain integer
matrix mode. I used the same fallback
bias guard as in my PR 1183.

## Ordering

Each of the two panels of step 15
has three 8192-byte X slices and
32768 bytes of weights. The W5 copy
uses just the last X slice in the
upper panel. WG0 and WG1 read the
other two slices and the weights.
WG2 commits four products per panel.
Its wait for at most one group and
the local join retire the upper
panel before the copy. The lower
panel is disjoint. No other warp
uses the W5 destination for L4.

All groups still acquire the transfer
before using W5. Each waits for all
eight projection operations before
its lead warp reaches the return of
stage one. That return joins three
warps at barrier seven. The next
step one still requires the remote
credits before it can reuse the
stage.

## Host checks

I extracted the predicates and the
order of the joins and transfer.
I checked the panel intersections
at 16-byte granularity. I modeled
the final steps and cross-visit
handoffs at one receiver, including
the split step 13, both step 15
acquisitions, gates four, nine and
ten, the W5 copy, head and stage
reuse. The model treats remote
credits as prerequisites and checks
transitive order as well as cycles.

I compared the promoted schedule,
the PR 1195 position, this position
and two earlier gate nine variants.
At 0, 1, 2, 3, 4, 17, 34, 65 and
264 visits the 45 schedules covered
111150 nodes, 168630 edges and
52450 order checks. All passed.
I caught 51 negative cases covering
premature reuse, failed acquisitions,
cycles and overlapping destinations.
Omitting the WG0 copy dependency in
the original abstract schedule still
left an ordering through the later
WG2 arrival. I kept all acquisitions.

The generated full coverage, walk,
host, dirty buffer, row graph and
bias checks matched PR 1183. The
credit test matched PR 1160. The
address and D4 tests matched PR 1181
after normalizing the source path.

## Native inspection

Relative to the guarded PR 1177
control, 62 of 63 CUDA 13.4.92
bodies match. The closing square
kernel goes from 3784 to 3776
instruction slots with 168 registers.
I checked the 16 final L4 sites,
eight projection sites, the named
barrier counts, the W5 transfer and
the stage return in the disassembly.

| Release | Arrival slot | W5 copy slot | L4 drain slot |
|---|---:|---:|---:|
| After projection commit | 3317 | 2999 | 3013 |
| At epilogue entry | 3023 | 2999 | 3014 |
| Before copy | 2983 | 3000 | 3014 |

These are instruction positions,
not cycle counts. The disassembly
check also caught six injected
errors. There are no frames or
spills. All 1190 matrix sites use
the plain form and 1936 mixes keep
opposite parity. On CUDA 12.8.93
all 63 bodies match the guarded
control, with the original 24 and
56 byte frames in that control.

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
