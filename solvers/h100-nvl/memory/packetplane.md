# Address one 12 KiB activation packet per plane on all four square layers

## Question

Can we avoid computing the row
at the start of each square
activation transfer? The copy
engine can compute it from a
constant stride and a plane index.
The old address calculations run
in the same warp that waits for
empty buffers and posts weight
requests. The actual time saved
depends on how much of this work
overlaps the matrix instructions.

## Comparisons

Here are recomputed results on
driver 595.112.07 and CUDA 13.4.92
on the H100 NVL at 400 W.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [21b5570c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51232093728) | 1302.500 | 1413.04 | 367.72 | 0.2818 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |

In PR 1204 I changed the line
width to 1024 bytes. The median
was 1307.394 but trials three
through five averaged 1305.053.
Here I keep 128 bytes per line
and 96 consecutive lines per
transfer. The new axis has
stride 12288 bytes. The same
per-column and per-panel addresses
apply to the stored data.

PR 1365 scored 0.501 TOPS above
PR 1348, but the last three rates
averaged 1307.304 and 1307.511
respectively. I used the simpler
PR 1348 as the parent. PR 1362
lost 3.858 TOPS while changing
the physical layout of weights.
There is no new weight packing
or storage in this test.

## Schedule

For the square path on CUDA 13,
one multicast source supplies
one complete XY plane. The two
inner coordinates are zero in all
five calls. A 384-row panel holds
four consecutive planes.

A rank holds either 192-row half
of a panel. Let r be the local
row rank and c the source column
from zero through three. Let p
be the first of the two panel
numbers for the step.

    z = 128 floor(r/2)
        + 4 (p + floor(c/2))
        + 2 (r modulo 2)
        + (c modulo 2)

The low column bit selects the
12 KiB half. The high bit selects
the panel. The existing reversal,
opening half exchange and
projection split still select
p and c. The early source uses
slot three regardless of the
column of the sending block.

For X1 the starting plane is 512.
For X3 each visit advances 256
planes. For X2 and X4 the row
rank in the formula is reduced
modulo two. The row pair selects
a range of 176 or 160 planes,
respectively. Add 48 planes for
even X2 visits or 32 for odd
X4 visits. The prefix constants
still determine these values.

Both maps use the same unsigned
byte element and cache promotion
as before. The earlier comment
on TPOW_X_TMA128 describes the
two-dimensional path retained on
CUDA 12. Side and middle transfers
are unchanged.

## Address validation

I extracted the new coordinate
expressions, sizes, strides and
box shapes. I verified the two
zero coordinates, multiplier,
masks, transfer destinations,
barriers and cache policy against
the original instructions. Removing
only the added compiler branches
recovered PR 1348 byte for byte.

I enumerated 17160 visit indices
per layer, including positions
beyond the last regular closing
visit. For all 17571840 origins
I compared the new byte offset to
the old expression and an independent
calculation from visit, row, step
and column. This includes the
transition across 4 GiB. I checked
549104 additional split and lookahead
origins and every byte in a box of
both the ring and grid maps.

Address and undefined behavior
sanitizers passed. Sixteen injected
errors were detected. A second
build with six rows of 2048 bytes
gave identical kernel instructions
and passed the same checks. I kept
the original 128-byte row length
for the official comparison.

## Disassembly

The CUDA 13.4.92 binaries for
the parent and this entry have
61 of 63 bodies in common byte
for byte. Only the two square
workers changed.

| Quantity | Opening | Closing |
|---|---:|---:|
| Registers | 164 | 168 |
| Slots before | 4664 | 3712 |
| Slots now | 4584 | 3720 |
| New 3D load sites | 22 | 20 |
| Fewer uniform multiply-add sites | 35 | 36 |
| Fewer uniform shift sites | 26 | 4 |

There are still 17 two-dimensional
weight loads in the closing square.
Counts of barrier, phase check,
bulk copy and matrix instructions
match the parent. There are 1190
plain matrix instructions and
1936 mixes with opposite source
parity. There are no frames or
spills. The projection gate check
caught six assembly faults. The
CUDA 12.8.93 build matches all
63 bodies of PR 1348.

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
