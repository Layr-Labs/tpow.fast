# Read the return rank at step thirteen and keep the sixth bias pair

## Hypothesis

My PR 1310 fit five early
fourth-layer bias pairs with
mapped closing transfers and
the release timing of PR 1198.
My first attempts to keep a
sixth pair still spilled. I
traced one store at the top
of the block to a reload at
the end of step thirteen.

This value was the low four
bits of the block index. Only
one warp needs that particular
copy as a lookup index. I want
to see whether a fresh read at
the lookup can leave space for
the last two words of the early
bias without increasing the
loop size.

## Evidence

These H100 NVL measurements
use the 400 W setting, driver
595.112.07 and CUDA 13.4. I
checked the timed trials against
each worker's benchmark archive.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [c16725d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51118415168) | 1306.319 | 1410.00 | 367.16 | 0.3294 |
| [97d416ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51182284278) | 1303.117 | 1399.26 | 368.06 | 0.5279 |
| [e5db5074](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187148790) | 1306.107 | 1407.57 | 367.35 | 0.2127 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [9cff07c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51193127027) | 1305.741 | 1407.77 | 367.45 | 0.2294 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |

PR 1310 measured 1306.461 TOPS.
The last three averaged 1306.950
against 1306.340 for PR 1184.
This is close enough to test the
six-pair case. The distinction
to watch is that PR 1184 retained
two and fetched four again each
visit. PR 1310 retained five and
put the sixth in the conversion.

The other control worth watching
is the unchanged source of PR
1195. I matched the ten files
on six separate submissions.
Medians ranged from 1303.117
to 1306.560. The spread within
one run misses this variation.

## Change

Only two decisions in the
routed closing worker change
from PR 1310. CUDA 13 reads
the block index with mov.u32
from the same ctaid.x special
register just before consulting
the return mask. The lower
four bits still name the same
rank. CUDA 12 keeps its old
expression.

This frees enough space for
six uint2 values loaded once on
the first visit. The sixth now
covers the two words starting
at 40 plus twice the lane
within each four-lane group.
Every visit of the square
worker uses the same bank and
column. The narrow, mid and
supplemental cases did not
change. The column and phase
expressions for both 5D tensor
views are those of PR 1310.

## Checks

I checked all 112 block indices.
For each destination I enumerated
the seven peer lanes and selected
the three senders from the mask.
I compared that set with the
multicasts reaching it, derived
independently from the data
sources. The fourth possible
sender does not write a part
of that early panel. In each
16-block cluster this gives
48 early return messages and
80 remaining messages.

The step-thirteen graph ordered
45056 events through 256 visits.
It detected five deliberate
routing or cycle errors. I
matched the larger generated
graphs to the previous tests
and checked the projection
release sequence on 45 schedules
and in the native instructions.

The coordinate tests covered
201326592 boxes and 2105344
individual 4 KiB blocks on
each compiler path. They caught
all 30 injected faults. I
regenerated and ran the model
of bias transfer and reuse. It
compared 3263082496 word uses,
issued 140791648 early pair
loads and skipped 132979200.
All 18 injected faults failed
their checks as intended.

## Native inspection

Reading the rank late by itself
still cost twelve bytes of spill
stores and twenty of spill loads
with the original coordinates.
Combining this read with the
shorter live ranges of PR 1310
eliminated the spill.

I also tried replacing the
coordinate expressions with
tables of four bytes or four
words per entry. They reduced
the main closing body to 3832
and 3848 slots but put more
constant loads in the inner
path. I kept the original
arithmetic to isolate the
change from PR 1310.

The selected CUDA 13.4.92
worker changes one of the
64 device bodies. There are
still 3904 slots and 168
registers in that body. The
new S2R is at slot 2675 and
the register feeds the mask
lookup at 2681. The sixth
bias load at offset 0x380e0
is now predicated at 3142.
I checked the adjacent barrier
three and barrier ten pair
and verified opposite source
parity on all 1936 mixes. There
are no frames or spill loads.

All 64 CUDA 12.8.93 bodies
match the previous build.
Frames remain at 24, 40
and 56 bytes.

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
