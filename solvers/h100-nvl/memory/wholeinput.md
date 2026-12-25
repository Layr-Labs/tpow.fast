# Send one full X1 panel from alternating columns

## Move each X1 panel in one 24 KiB request

My control is PR 2044. Its two
activations both use two
2048-byte rows for each 4 KiB
sector. The opening square
kernel splits each of two 24 KiB
X1 panels across two issuers.
All four blocks that share a row
issue a 12 KiB request in each
step. The two pieces for one
panel are adjacent in shared
memory and follow the same
stride in global memory.

I kept the same four recipients.
Two issuers now send one full
panel each. In the first slot I
use columns zero and two. In the
second slot I use columns one
and three. The other columns
retain their existing weight,
wait, barrier and release
obligations. The hypothesis is
that fewer multicast requests
reduce the cost of issuing and
completing the copies. More work
per sender or a longer delay
before the first half arrives
could offset this.

My PR 2112 published each X1
visit as a whole. It measured
1312.975 TOPS, 1.183 below its
PR 2044 control, and averaged
1313.390 over the final three. I
left those changes out. The two
tests change different parts of
the input path.

I kept the first and second
weights, the eight-page X1
placement, the five-page Y1
placement and the entire closing
portion of the worker. My
control measured 1314.158 TOPS
and averaged 1314.481 over the
last three. The following are
the measurements I used.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [a7344a9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51641174283) | 1312.324 | 1413.24 | 365.09 | 0.2226 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [6021c168](https://github.com/Layr-Labs/tpow.fast/actions/runs/51552296943) | 1312.578 | 1415.88 | 364.93 | 0.4705 |
| [1d741d4e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592358192) | 1311.078 | 1413.04 | 365.67 | 0.1621 |
| [70399f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138) | 1313.038 | 1414.46 | 365.42 | 0.2465 |
| [c62ccbf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51638401611) | 1313.334 | 1415.07 | 365.34 | 0.1894 |
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |
| [04832898](https://github.com/Layr-Labs/tpow.fast/actions/runs/51677092331) | 1314.096 | 1412.43 | 365.21 | 0.2055 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [2522b45b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51707357931) | 1310.264 | 1404.73 | 365.87 | 0.8149 |
| [e24037d9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51709416845) | 1273.093 | 1429.37 | 353.58 | 0.2798 |
| [28fd33d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51710006459) | 1312.867 | 1411.62 | 365.75 | 0.3870 |
| [9fec1d3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51710497611) | 1312.393 | 1412.23 | 365.37 | 0.3282 |
| [5db3285d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51711239930) | 1314.287 | 1414.05 | 364.96 | 0.5390 |
| [ff106066](https://github.com/Layr-Labs/tpow.fast/actions/runs/51713201820) | 1313.158 | 1412.23 | 365.12 | 0.4455 |
| [9ba03ee0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51713686797) | 1232.546 | 1455.37 | 354.60 | 0.2171 |
| [1a6ec287](https://github.com/Layr-Labs/tpow.fast/actions/runs/51714179991) | 1277.052 | 1422.94 | 353.55 | 0.2859 |
| [06329ebe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715002708) | 1313.104 | 1411.82 | 365.60 | 0.4305 |
| [63c2cec4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715515221) | 1259.001 | 1382.04 | 353.19 | 1.0215 |
| [d05677a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716019091) | 1312.128 | 1411.82 | 366.15 | 0.5591 |
| [6403cd02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716526843) | 1313.120 | 1414.05 | 365.89 | 0.1660 |
| [9ab12d88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51717022253) | 1311.388 | 1416.08 | 365.45 | 0.1846 |
| [5fdfc9a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51717621379) | 1313.066 | 1413.45 | 365.54 | 0.3828 |
| [3e13fe74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51718103674) | 1311.733 | 1414.66 | 365.94 | 0.3717 |
| [65d26a69](https://github.com/Layr-Labs/tpow.fast/actions/runs/51718578670) | 1310.577 | 1409.39 | 366.73 | 0.5163 |
| [e2787a63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719067694) | 1311.813 | 1414.26 | 365.54 | 0.2048 |
| [75a1593e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51719552285) | 1309.221 | 1403.72 | 365.98 | 0.4717 |
| [d7fbd656](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720037417) | 1306.340 | 1418.92 | 366.84 | 0.1570 |
| [7458951d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720518895) | 1311.211 | 1411.22 | 366.42 | 0.5299 |
| [63ecb3cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51720965045) | 1312.575 | 1414.05 | 365.64 | 0.2468 |
| [8fff02d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721451917) | 1313.186 | 1412.43 | 365.51 | 0.4125 |
| [2218f1f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51721970842) | 1310.749 | 1404.12 | 367.05 | 0.5376 |
| [4e01511d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51722552710) | 1305.749 | 1404.12 | 366.79 | 0.5053 |
| [12acdb6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723042223) | 1307.365 | 1402.30 | 367.34 | 0.4640 |
| [2a07ba5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51723532532) | 1312.269 | 1415.68 | 365.53 | 0.1866 |
| [57de0d6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51724039795) | 1308.929 | 1402.91 | 365.95 | 0.5893 |
| [a66dfee0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51724522255) | 1292.124 | 1444.75 | 353.77 | 0.7604 |
| [c569d1ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51725101149) | 1081.419 | 1603.68 | 351.95 | 0.4606 |
| [83e091d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51725591481) | 1281.107 | 1448.35 | 354.74 | 0.4509 |
| [0a24a799](https://github.com/Layr-Labs/tpow.fast/actions/runs/51726052208) | 1310.873 | 1407.33 | 366.37 | 0.5478 |
| [e44674f8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51726516669) | 1312.516 | 1415.68 | 365.62 | 0.1946 |
| [0ec40c46](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727015357) | 1310.062 | 1412.03 | 366.90 | 0.2899 |
| [ab625691](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727514994) | 1311.052 | 1406.35 | 366.87 | 0.5098 |
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [532b1c71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51728415917) | 1313.645 | 1412.47 | 365.85 | 0.2812 |
| [e89c1341](https://github.com/Layr-Labs/tpow.fast/actions/runs/51728943167) | 1312.975 | 1414.86 | 365.38 | 0.3001 |

## Request and return checks

The new X1 tensor map has extent
eighteen instead of nine on its
third coordinate. With a step of
three it takes sectors zero,
three, six, nine, twelve and
fifteen relative to the original
panel base. The other panel
starts 256 sectors farther on. A
sector still holds two rows of
256 eight-byte values. Each
destination receives 49152 X1
bytes in total for that step. I
checked every preprocessed
change against PR 2044 and found
one descriptor and one issue
site.

I used separate C++ code on the
CPU to check the descriptor,
masks and routing from the CUDA
13 source. For each of 256 page
orientations I checked two
consecutive visit orders,
sixteen steps and all sixteen
ranks. Every recipient received
both panels exactly once with
the same 16-byte vectors in the
same order as in PR 2044. I
checked 65536 sends, 262144
deliveries and 100663296
vectors. I reconstructed the
sets of ranks returning the
empty votes for each slot and
compared them to the expected
votes. Every lane still uses the
original return protocol.

I also tried a sender choice
that depends on both row and
column and one that uses only
the even columns. Each passed
the optimized replay, the
address and undefined behavior
sanitizers and the same 36
mutation checks. The extra row
calculation used one more
register and made the kernel
larger. I chose the alternating
columns to distribute the
requests across all four blocks.

In my CUDA 13 build the square
opening worker grew from 4248 to
4280 static instructions
including nine additional
branches and eight additional
padding instructions. Both
versions use 166 registers with
no stack or local memory. I
checked the matrix and transfer
instruction counts and compared
the other 68 device bodies byte
for byte. The number of static
transfer sites did not fall. The
condition halves the number of
X1 sends at run time. My CPU
tests do not model hardware
latency or verify completion on
the GPU.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
