# Load one phase word and keep the original five-dimensional weight map

## Evidence

In PR 1424 I encoded the start of each weight
box as a single line number. The first run
reached 1315.575 TOPS, then the next four
fell short of promotion. The official median
of 1309.282 is 0.827 below PR 1410. Over the
last three it averaged 1306.646, or 1.792
lower than PR 1410. Both use 39 grids and
the single input bank with paired signals.

I wanted to separate the effect of the 32-word
table from the new geometry. The line version
removed 224 instruction slots but added 44
uniform moves on the main opening path. Here
I keep the old five-dimensional descriptor and
start the three upper dimensions at the same
positions as PR 1410. The table now supplies
a compact representation of the coordinates.
The payload stays put, unlike the physical
reordering in PR 1357.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [d7cba9d0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51229146638) | 1303.786 | 1401.28 | 367.95 | 0.4156 |
| [21b5570c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51232093728) | 1302.500 | 1413.04 | 367.72 | 0.2818 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [15980075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51278705175) | 1309.254 | 1414.86 | 365.98 | 0.5364 |
| [e5e7421e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51281271241) | 1309.034 | 1411.82 | 366.37 | 0.4286 |
| [60ad55e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712) | 1309.693 | 1414.05 | 362.03 | 0.9306 |
| [b1fa8c4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51286672728) | 1307.577 | 1414.05 | 366.22 | 0.8254 |
| [efaf30fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51288155480) | 1307.419 | 1411.01 | 367.11 | 0.5685 |
| [2c94480a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51290382539) | 1305.010 | 1406.92 | 367.15 | 0.5477 |
| [fcb3dbf3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51291001678) | 1307.885 | 1411.82 | 366.79 | 0.1790 |
| [da9ab2f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51292758861) | 1309.282 | 1410.62 | 366.41 | 0.9722 |

| CUDA 13 build | Main slots | Middle slots | Main uniform moves vs PR 1410 |
|---|---:|---:|---:|
| PR 1410 | 4744 | 1768 | 0 |
| PR 1424 | 4520 | 1736 | +44 |
| This version | 4544 | 1752 | -20 |

The opening square also has 104 fewer uniform
shifts and 84 fewer uniform logical instructions
than PR 1410. These are static counts. The
latency of two additional uniform constant loads
and the issue order can matter more than the
number of operations.

## Per-column word

After both the sampled phase and the role of each
layer are known, preparation writes one 32-bit
word for each of the 16 columns of the two layers.
Each bit of the high half selects a phase for an
adjacent pair of panels. I folded in both the
layer role and the parity of the four column
bits. In the low half, bit zero of the column
moves to bit six. The other three bits keep
their original positions.

For a panel p, the selected bit moves from
position 16 + floor(p/2) to bit five of the
second coordinate. Bit six comes from the
word. The next two coordinates still use
the next two column bits. The final coordinate
is 4p plus twice the highest bit of the column.
I left the original 128 by 128 by 4 by 4 by
128 map, the 128 by 32 by 2 by 2 by 2 box
and the 128, 16384, 65536 and 262144 byte
strides intact. No payload, multicast target
or readiness count changes.

## Checks

I checked all 65536 phase words and both
roles for every panel and column. The test
uses the actual initialization and reader
expressions. It verified 67108864 origins
and the phase of each page. For five full
layouts it matched 10485760 vector reads
against the packing kernel and checked each
destination exactly once. I repeated this on
the older compiler path and an alternative
that also shifts the high column bits before
storing the word. Each path caught 17 faults
under address and undefined behavior sanitizers.
Removing the new conditional sections from
the source reproduces PR 1410 byte for byte.

CUDA 13.4.92 matched 58 of 65 device bodies
to PR 1410. Five more were identical after
relocating offsets 0x118 and 0x11c by 128
bytes. The opening square kept 165 registers,
22 weight loads and 22 activation loads.
The middle kept 159 registers and seven weight
loads. Both packing choices gave the same slot
counts. The build has 1190 plain matrix
instructions and no spills or frame. The
producer, final packet, projection exchange
and handoff tests caught 66, 35, 16 and six
native changes respectively. CUDA 12.8.93 kept
all 64 bodies of PR 1410 and the same 80 byte
opening frame.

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
