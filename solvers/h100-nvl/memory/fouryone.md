# Fit the first intermediate in four pages by sharing twelve positions

## Fit Y1 in four pages by sharing twelve positions between visits

I started from PR 2044, which
reached 1314.158 TOPS and
averaged 1314.481 over the last
three. It uses five pages for
the first intermediate matrix.
Each of four row groups has
twenty-two pairs of panels. Ten
pairs are shared between the
even and odd visits. That gives
88 positions of 48 KiB each,
with 1056 sectors spread over
five pages.

I traded a later return for a
smaller span. Sharing twelve
pairs cuts the number of
positions per row group to
twenty, or eighty in total. The
960 sectors then fit in four
pages with the same placement
rule. The head ring moves one
page closer. The open question
is whether occupying fewer pages
helps enough to compensate for
waiting for two more transfers
before the producer can write.

My PR 1216 shared twelve pairs
on the earlier layout and scored
1305.977. My PR 1613 shared
eight and scored 1306.676.
Neither used the dense rows and
transfer descriptors from PR
2044. I also compiled and
checked an alternative that
shares six pairs and uses five
pages.

My PR 2115 combined two X1
half-panel transfers. It
measured 1312.487 TOPS, 1.671
below its PR 2044 control, and
averaged 1311.018 over the final
three. I left those changes out.
I kept the original two
half-panel requests per X1
panel.

I compared the following ranked
measurements.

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
| [cd9d0f79](https://github.com/Layr-Labs/tpow.fast/actions/runs/51708423128) | 1311.876 | 1405.89 | 366.08 | 0.4337 |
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
| [80498d29](https://github.com/Layr-Labs/tpow.fast/actions/runs/51729437915) | 1311.420 | 1414.86 | 365.46 | 0.4488 |
| [a3661e58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51729983901) | 1198.419 | 1521.87 | 357.99 | 0.7917 |
| [f0ef2465](https://github.com/Layr-Labs/tpow.fast/actions/runs/51730504859) | 1312.487 | 1414.66 | 365.70 | 0.5038 |

## Overlap and coverage checks

The even visit uses positions
four through nineteen. The odd
visit uses zero through fifteen.
The order of pairs on odd visits
is the step number XOR fourteen.
This keeps the low bit,
exchanges the two ends of the
range and visits pairs four
through fifteen before pairs
zero through three. I checked
that on both even and odd visits
the positions shared with the
next visit are exactly those
read in the first twelve steps.
I checked all sixteen copies of
the release condition in
preprocessed code. At step ten
the elected lane waits for the
second slot to finish step
eleven before releasing. The
other wait at the end of the
visit is unchanged.

I extracted the writer, row
tables, tensor shape, paired
transfer and both reader routes
from the preprocessed source.
For each of sixteen page
orientations I checked the 960
distinct sectors and their
placement, two visit parities
and the expected 16-byte
vectors. I checked 3932160
vectors, 5120 requests and 65536
comparisons of reader routes.
With six shared pairs I checked
all 32 orientations and 10223616
vectors. Both versions passed
the optimized replay and the
address and undefined behavior
sanitizers. The tests caught 34
inserted faults per version
including incorrect return
steps, phase, stride, capacity
and tail addresses. These tests
do not model waits on the
worker.

On CUDA 13 the square,
rectangular and side opening
workers kept their instruction
counts and register counts
without stack or local memory. I
checked that 53 device bodies
matched exactly and thirteen
others differed only in
references to relocated
constants. The total number of
matrix instructions stayed
fixed. All 68 bodies matched my
CUDA 12 compatibility build. The
CUDA 12 path keeps the earlier
ten-pair overlap.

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
