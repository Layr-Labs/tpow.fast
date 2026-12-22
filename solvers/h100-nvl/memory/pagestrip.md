# Place each Y2 row tile in one page with a forty KiB plane stride

## Hypothesis

Both the writer and reader of Y2
run on the same half of the device.
PR 1252 puts its pages near them.
I tried a layout that uses one
ordinary allocation and handles
each 2 MiB page independently.

PR 1262 changes only the bundle
length from PR 1195, from 65 grids
to 39. At 39, PR 1252 beat PR 1262
by 1.799 TOPS on the median and
2.786 on the final three's mean.
Clock also rose by 11.15 MHz. The
comparison includes the address
and copy changes and has one run
per variant. It suggests a place
to look for lower traffic.

## Controls

I checked five rates per run on
the 400 W H100 NVL with driver
595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [fdd01972](https://github.com/Layr-Labs/tpow.fast/actions/runs/51152544996) | 1306.361 | 1415.27 | 366.34 | 0.1811 |
| [0b75574b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160721231) | 1304.562 | 1404.12 | 367.71 | 0.3595 |
| [446aad48](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160020469) | 1299.612 | 1408.38 | 368.64 | 0.6160 |

I used my PR 1198 opening and
projection schedule. I kept its
ordinary L2 step one request.
PR 1261 moved it into conversion
and lost 7.791 TOPS on the median.

## Storage

I kept the page measurement and
the two tensor shapes from
0xChqrles in PR 1252. I removed
the virtual memory operations,
handle sorting and remapping.
I kept K at 39 so each 192-row
tile can own a page. A strip is
four pages and holds 768 rows.

The allocation is 86369107968
bytes, or 80.4375 GiB. If it
fails, I use the ordinary dense
buffer and the portable kernels.
A dense startup graph is allowed
only on the dense path. The page
path embeds online. A very short
tail can use the dense fallback
inside the same array.

Each 192 by 128 panel has six
4 KiB planes. For panel p and
measured phase b, the first slot
inside the page is

```
64 * (p / 4) + 4 * (p % 4)
    + (((p >> 1) ^ (p >> 3) ^ b) & 1)
```

All divisions are integer. The
next five slots have stride ten.
In one group of 64 slots the
bases have residues 0, 4, 8 and
2 modulo ten before adding zero
or one. The four possible pairs
of residues are disjoint. The
highest index is 12 + 1 + 50.
A wrong phase affects locality
only. Adjacent even and odd
panels still start 16 KiB apart.

For the H100 NVL mask 0x0ab000,
eleven planes of every twelve
have the requested parity. This
is a property of the addresses,
conditional on that model. I have
no hardware measurement of the
actual fraction of local reads.

On L2 the old stage fourteen
address includes half a stride.
Each group writes the planes at
minus and plus half a stride.
On L3 a square sender supplies
three planes and a narrow sender
supplies six. The tensor copies
restore the original contiguous
layout in shared memory.

## Independent tests

I compiled the address and
transfer expressions in a host
model. Across both phases of all
41184 pages, 14496768 out of
15814656 selected slots had the
intended parity. Each page had
192 distinct live slots. The
largest exclusive address matched
the allocation size exactly.
I checked the base for every
thread, each displacement on
boundary pages and all three
sender shapes. All nine address
faults were detected.

I checked every length from one
through 494208 units for rounding,
clear coverage and side work. The
full schedule uses 9987 regular
visits and 309 side packets.
The producer and consumer walk
checked 26592704 output tiles,
including all full grid counts
and short or partial bundles.
The host schedule and dirty
buffer tests ran 1290813 cases
each. I checked 300220416 lane
cases for input and Y1 credits.

At full size the two dependency
graphs have 523942848 and
507024960 events. Both drained
with zero mismatches. I also ran
34, 65, 127, 264, 511, 515 and
1056 visits. The 264-visit
graph tests included 30 injected
faults. The bias model checked
1969795072 words.

## Native code

I tested keeping four early bias
pairs in narrow L3. With CUDA
13.4.92 the narrow closing kernel
used a 48-byte frame with 76 spill
store bytes and 92 spill load
bytes. I kept the two-pair setting
from PR 1252.

The selected build has zero
frames or spills. Its square
opening uses 4656 slots and 164
registers against 4664 and 164
in PR 1198. Square closing grows
from 3776 to 3928 slots at 168
registers. All 1936 counted
mixes have opposite source
parity and there are 1190 plain
matrix instructions. Both builds
retain 54 of 63 common device
bodies byte for byte and add the
page sampler. CUDA 12.8.93 keeps
the 24 and 56 byte frames from
PR 1198.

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
