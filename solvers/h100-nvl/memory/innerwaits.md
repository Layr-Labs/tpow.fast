# Suspend only the regular inner refill waits on the square clusters

## Hypothesis

A producer can wait for an old
multiply to release its shared
storage even when all other work
on that stage is done. A longer
suspension hint can reduce the
number of times it polls while
waiting. A late wakeup could
also delay a new multicast.

## Controls

I read the top-level sources and
checked the five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [50d5d8a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/50897098404) | 1302.451 | 1411.62 | 367.13 | 0.6453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [fde975c9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51109629348) | 1305.210 | 1409.19 | 366.99 | 0.2037 |
| [aa5bf298](https://github.com/Layr-Labs/tpow.fast/actions/runs/51110405788) | 1306.850 | 1408.58 | 366.94 | 0.1082 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |

PR 942 by akki-rock05 tested a
longer suspension hint on an older
worker. I checked the wait helper.
The last three trials averaged
1299.770 TOPS, well below its
median. That run does not establish
a gain from the hint today.

For the new experiment I used
PR 1198 with the earlier gate at
barrier ten. I checked the changes
in PR 1205 and PR 1207 by 0xChqrles.
The latter isolated my wider
input slabs on the gate in PR 1195.
The last three averaged 1305.688
compared with 1306.998 for PR 1195
and 1307.442 for PR 1198. I kept
the dense ring, original weight
layout and original packet sizes
from PR 1198.

My PR 1209 had a higher median
with three early weight sources
but the last three trials averaged
1307.292. That is within 0.150 of
PR 1198. I kept two sources to
isolate the wait change.

## Scope

Only tpow_solver.cu differs.
On CUDA 13 or later, the square
worker uses the existing ready
wait helper to acquire empty
buffers on steps two through
thirteen. This applies to L1
through L4. The helper adds the
10000000 ns suspension hint to
the parity check. Each failed
check repeats. The hint does
not authorize reuse of a busy
stage.

The first two and last two steps
retain the shorter poll, including
the split credits in L4. The
first two copies at startup
still have no prior reader to
wait for. The ready barriers and
return masks stay unchanged.

## Phase checks

I extracted the three changed
blocks and logged each wait
under a host stand-in. I used
an independent counter on each
of four addresses. Step i of
the full stream after the first
two copies waits for the slot
released by step i minus two.
Its phase alternates on each
return to that slot.

The check included 17160 visits
on each opening layer, 16645 on
each closing layer and sixteen
steps per visit. That gives
1081760 steps and 1081752 ordinary
waits per configuration. I modeled
the separate step one and fifteen
paths on L4. Its additional high
credit is outside these counts.
I checked the old source for that
credit separately.

Of these waits 811320 took the
new path. The alternatives with
the first two steps alone and
all regular refill sites gave
118568 and 1048463. All three
gave zero changes on CUDA 12 or
outside the square path. Each
version caught nine faults in
address, count, phase or hint
selection.

I reran coverage, walk, dirty
buffer, host schedule, row graph
and bias checks from PR 1183,
the credit checks from PR 1160
and address and D4 checks from
PR 1181. The generated inputs
matched after normalizing paths.

## Native inspection

I counted static instruction sites
in the two affected square workers
on CUDA 13.4.92. Each cell gives
the opening and closing values.

| Variant | Slots | Phase checks | Sleep sites |
|---|---:|---:|---:|
| PR 1198 | 4664 / 3776 | 113 / 101 | 25 / 22 |
| First two | 4672 / 3792 | 117 / 106 | 29 / 26 |
| Inner twelve | 4712 / 3808 | 129 / 111 | 39 / 31 |
| All regular | 4704 / 3808 | 133 / 116 | 45 / 37 |

These counts do not measure how
often the GPU suspends a warp.
The inner option leaves the end
steps alone while testing most
waits. It retains 164 and 168
registers, 46 and 42 bulk and
tensor copy sites, no frames
and no spills. I checked the two
closing gates, W5 request and
acquisition, drain and return.
The 1190 plain matrix sites and
1936 mixes at opposite parity
remain. The other 61 bodies match.
All 63 bodies match PR 1198 on
CUDA 12.8.93, including the 24
and 56 byte frames.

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
