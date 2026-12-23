# Encode each opening weight box with one line coordinate

## Evidence

My control is the 1310.109 TOPS entry in PR
1410. The official target is 1312.900 TOPS.
The 48 grids of PR 1422 reduced boundary
count and eliminated padding but reached
only 1305.010. I restored 39 grids and used
the original pair of 32 KiB weight transfers.

I also checked the new PR 1423 from akki-rock05.
It changes weight ordering, CPU work and launch
overlap on the GPU path of my PR 1416. Its
median of 1307.885 and last-three average of
1307.620 are both below PR 1416. PR 1357 moved
the measured phase into the top coordinate of
the opening map. That changed the physical
order, removed 104 square instruction slots and
lost 2.572 TOPS versus PR 1348. PR 1310 tried
combining column and phase information in a
register on the closing path. The six-pair
version in PR 1312 did not improve it.

Here the packing is identical to PR 1410. I
use a 128 byte table specific to the measured
phase, then move the origin of each 32 KiB
box to a single line coordinate. The question
is whether this removes useful work on the
path to the transfer. More moves or a slow
constant load could erase the savings.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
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
| [9f6a77b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51277525573) | 1307.399 | 1408.58 | 366.23 | 1.2995 |
| [15980075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51278705175) | 1309.254 | 1414.86 | 365.98 | 0.5364 |
| [34dc9203](https://github.com/Layr-Labs/tpow.fast/actions/runs/51279598165) | 1257.651 | 1451.44 | 353.60 | 0.5582 |
| [e5e7421e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51281271241) | 1309.034 | 1411.82 | 366.37 | 0.4286 |
| [60ad55e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712) | 1309.693 | 1414.05 | 362.03 | 0.9306 |
| [3578f041](https://github.com/Layr-Labs/tpow.fast/actions/runs/51285195497) | 1306.575 | 1406.15 | 366.70 | 0.8558 |
| [b1fa8c4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51286672728) | 1307.577 | 1414.05 | 366.22 | 0.8254 |
| [efaf30fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51288155480) | 1307.419 | 1411.01 | 367.11 | 0.5685 |
| [f76e8118](https://github.com/Layr-Labs/tpow.fast/actions/runs/51288802333) | 1305.433 | 1409.19 | 367.31 | 0.3823 |
| [2c94480a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51290382539) | 1305.010 | 1406.92 | 367.15 | 0.5477 |
| [fcb3dbf3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51291001678) | 1307.885 | 1411.82 | 366.79 | 0.1790 |

## Weight boxes

After sampling the front allocation I build
32 words, one per layer role and output column.
The high half holds the 16 measured bits after
accounting for the column parity and layer.
The low half puts column bits 0 through 3 in
positions 6, 8, 10 and 12. The two panels of
each pair use the same phase bit. The line
number is the low half plus 8192 times the
panel number plus 32 times that phase bit.

The first coordinate and the last three start
at zero. The second runs up to 259424. Its
dimension is 259456 lines. The three upper
dimensions each contribute zero or one stride
of 16, 64 and 256 KiB. Subtracting these three
strides from 32 MiB gives the extent of the
line dimension. The last line of the last box
ends precisely at 32 MiB. Logical coordinates
can name overlapping regions as in the
activation map. I tested which coordinates are
actually used. The set of selected vectors
covers the allocation once.

The 128 by 32 by 2 by 2 by 2 box, weight
order, multicast masks, bias and output
layout all stay the same. The change is for
CUDA 13 with the full opening boxes and
the dense closing path. The original map
remains for CUDA 12 and split opening loads.

## Checks

I compared the ten files to PR 1410 and
removed the new conditional sections from a
test copy to reproduce its source. I checked
the actual table initialization, coordinates,
tensor shape, stride and packing expressions
under address and undefined behavior sanitizers.
For each compiler path I covered all 65536
phase words, 67108864 box origins and all
10485760 vector addresses across five complete
layouts. The tests compared every 16 byte
vector to the packer and the phase of its 2 MiB
page. Each path caught 17 injected errors.

On CUDA 13.4.92, 58 of 65 device bodies are
identical. Five more differ only in relocated
constants. Offsets 0x118 and 0x11c became
0x198 and 0x19c. I compared the two opening
kernels with two alternatives. The first
computes the offset from scratch, the second
stores all 1024 origins in 16 bit units of
4 KiB. Both passed the same address tests.

| Layout | Square slots | Middle slots |
|---|---:|---:|
| PR 1410 | 4744 | 1768 |
| Computed directly | 4664 | 1776 |
| Full table | 4536 | 1736 |
| 32 words | 4520 | 1736 |

The chosen square has 148 fewer uniform
shifts, 152 fewer uniform logical operations
and 44 additional uniform moves. It still
has 22 weight and 22 activation tensor loads.
The middle retains seven weight tensor loads.
Both retain their register counts of 165
and 159. The build has 1190 plain matrix
instructions and no spills or frame. The
producer, final packet, exchange and handoff
checks detected 66, 35, 16 and six deliberate
changes in the native instructions. CUDA
12.8.93 retains all 64 device bodies and
the 80 byte opening frame of PR 1410.
Both CUDA 12 build logs also report the
same C7519 insertion in the closing square.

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
