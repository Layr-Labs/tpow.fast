# Precompute four opening tensor coordinates per panel in a single word

## Hypothesis

There are five coordinates in
the opening weight request. The
first is zero. The other four
each fit in a byte. A lookup can
remove the phase extraction and
the rearrangement of the column
bits from the elected lane before
each multicast.

I adapted the lookup idea from
PR 1230. I use it on the opening
pair and store all four varying
coordinates together. Each entry
describes one individual K128
panel. Columns 14 and 15 and the
regular columns use the same
representation. The CUDA 12 path
and the entire closing pair
are unchanged.

## Measurements informing the test

I compared the sources and
recomputed all five rates from
the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [c945db51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51133800282) | 1303.777 | 1412.84 | 367.27 | 0.6405 |
| [27b2e3a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51134508193) | 1305.614 | 1406.35 | 366.77 | 0.1915 |
| [62b09176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51135237996) | 1305.750 | 1405.14 | 366.34 | 0.1626 |
| [274d2084](https://github.com/Layr-Labs/tpow.fast/actions/runs/51136002471) | 1305.451 | 1406.76 | 366.90 | 0.4446 |
| [30f4f1af](https://github.com/Layr-Labs/tpow.fast/actions/runs/51136733689) | 1305.538 | 1408.18 | 367.24 | 0.3660 |

PR 1198 is my direct control.
Its final three trials averaged
1307.442 against 1305.879 for
PR 1177. The split weight request
in PR 1231 scored 1305.614.
The closing coordinate lookup
in PR 1230 reached 1303.777.
That entry also changed the
closing layout. The experiment
here preserves the layout at
both ends. PR 1232 combined a
three-source upper panel and the
early projection release with
other changes including a local
W5 copy. I retained the original
projection transfer and host path.

In PR 1233 the sixteen row
selectors ride in the existing
metadata on fixed-column blocks.
That scored 1305.451 with a late
mean of 1306.628. I also tested
the split on W1 in PR 1234.
It scored 1305.538 with a late
mean of 1305.867. I restored
the original full-step returns.

## Representation

Only tpow_solver.cu differs.
After the opening placement
probe selects the 16-bit phase
word, I build and copy 4096 bytes
of constants before enabling
the pipeline. An error on that
copy leaves the pipeline disabled.

The table covers two weights,
sixteen columns and thirty-two
panels. For a given panel, one
phase bit is selected by its
pair number. I combine that bit
with column parity and layer parity.
The column's low bit and the
result choose a multiple of 32
from zero through 96 for Y.
Z and W take values zero or two.
The last coordinate is four times
the panel plus twice the high
bit of the column, at most 126.
The original packing function and
the boxes of 128 by 32 by 2 by
2 by 2 bytes are unchanged.

## Native alternatives

I built four versions on CUDA
13.4.92. The table counts the
instructions in the square opening
body. The last column is the
sum of static instructions strictly
between the 2D and 5D multicast
at its 22 weight request sites.

| Layout | Added bytes | Body | Between |
|---|---:|---:|---:|
| PR 1198 | 0 | 4664 | 668 |
| Shift phase after inversion | 0 | 4568 | 557 |
| Pair encoded as two words | 4096 | 4480 | 490 |
| Four words per panel | 16384 | 4416 | 426 |
| Four bytes per panel | 4096 | 4368 | 381 |

The two-word entry uses a single
64-bit constant load and needs
four extractions and a panel bit.
The sixteen-byte entry uses two
64-bit loads and register moves.
For the selected four-byte entry
the compiler emits four uniform
byte loads directly into the
coordinate registers. This gives
the shortest instruction span.
Four constant loads can still
cost more time than arithmetic,
so the ranked test is necessary.

The square kernel uses 164
registers. The 4 by 2 kernel
drops from 1736 to 1696 static
instructions at 159 registers.
The paired opening kernel drops
from 8080 to 7976 at 162 registers.
The other 60 bodies match PR
1198 byte for byte. There are
no frames or spills. All 1936
mixes preserve opposite input
parity and there are 1190 plain
matrix instructions. On CUDA
12.8.93 all 63 bodies match PR
1198, including the original
24 and 56 byte frames.

## Host verification

I extracted the coordinate builder,
request indices and packing address
from the actual source for each
of the four versions. I enumerated
all 65536 possible placement words
and checked 67108864 entries per
version. Each panel gathers eight
4 KiB pages. The replay matched
the packing addresses for 536870912
pages per version, with every page
covered once per placement word.
Each version caught eight injected
faults.

A separate test on the selected
table checked 163840 weight vectors
and 17307648 activation half-panels
over 270432 rows. It caught eleven
injected faults. The host coverage,
D4, credit, bias, dirty-buffer and
progress tests match the parent
after path normalization. There
are no changes to the visit count,
matrix order, byte count, barriers
or head reductions.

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
