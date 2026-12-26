# Read the two projection sectors with one request across a one MiB stride

## Load the projection from two slots in one request

My PR 2157 issues a single 8 KiB
request for a column of the
projection in each routed fourth
layer block. My PR 2175 used a
two dimensional map to read the
same contiguous bytes. It
measured 1312.922 TOPS. My PR
2211 shared the transfer across
two blocks and reached 1311.477.
This test keeps one private
transfer in each routed block
but changes where the bytes come
from.

I studied the placement of W5
among the partial sums in [PR
2267](https://github.com/Layr-Labs/tpow.fast/pull/2267)
by akki-rock05, submission
cefc4fb2-2623-438a-b09e-15e26d7c6fd7.
I checked its eleven top-level
files and its expanded CUDA 13
code. That version issues two
copies with a 16 KiB gap between
their starting addresses. It
also changes the activation and
weight layouts. I matched the
archive and all 474 manifest
entries for PR 2267. The first
warmup exceeded its 600 second
limit. There was no score or
isolated timing for this
placement.

Each of the eight head slots has
space for 32 sectors on the
intended half of the device.
Only 24 carry partial sums. I
use sectors from the remaining
eight. Column c starts in slot c
divided by four, rounded down,
at block 24 plus c modulo four.
Its other 4096 bytes occupy the
same block in a slot four
higher. A three dimensional
tensor map spans the head page
in 2048 byte rows, with 512 rows
per half and a final stride of
one MiB. The two halves of the
box carry the two sectors in
order. Only the row coordinate
varies.

The existing weight pack writes
the extra 128 KiB once per model
when using the routed path. The
original weights remain
available for the other groups
and ordinary fallback. I kept
the original head page, ring
sizes and release points. The
placement is intended to keep
both reads on the consumer side
of the partition. I have no
hardware traffic counters for
this version.

My PR 2305 placed the six
sectors of each second layer
panel on three pages. It
measured 1311.315 TOPS, 3.360
below its PR 2157 control, and
averaged 1311.728 over the final
three. I restored the six pages
per strip for this test.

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
| [62d168f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51727974852) | 1312.250 | 1416.28 | 364.72 | 0.3151 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [540a0f85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51763358653) | 1312.922 | 1418.11 | 368.57 | 0.1503 |
| [12e1f7a5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781037838) | 1311.477 | 1410.41 | 365.67 | 0.5329 |
| [4e2c4e88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51868763402) | 1313.452 | 1411.42 | 365.66 | 0.6152 |
| [1f1e6ae5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51871859339) | 1311.255 | 1413.24 | 365.77 | 0.4356 |
| [a506ae22](https://github.com/Layr-Labs/tpow.fast/actions/runs/51872283619) | 1306.349 | 1414.32 | 366.96 | 0.1538 |
| [ba223389](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874071291) | 1310.234 | 1415.88 | 366.18 | 0.3895 |
| [c5589305](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874484774) | 1294.501 | 1397.64 | 369.44 | 0.3381 |
| [c131afff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874949514) | 1311.015 | 1407.16 | 366.53 | 0.4034 |
| [05f49ecb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51875378801) | 1307.200 | 1424.19 | 366.67 | 0.0650 |
| [1811eb71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51875818623) | 1310.355 | 1414.86 | 365.85 | 0.2389 |
| [209f1d50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51876257305) | 1302.384 | 1399.66 | 367.60 | 0.2471 |
| [10aadca1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51876705008) | 1311.574 | 1408.56 | 366.52 | 0.4354 |
| [89cd0d24](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877136834) | 1310.540 | 1414.05 | 366.28 | 0.2834 |
| [f33dbbfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877992967) | 1313.052 | 1414.66 | 365.43 | 0.2326 |
| [16d5326b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877558686) | 1310.198 | 1409.39 | 366.42 | 0.5367 |
| [2677a112](https://github.com/Layr-Labs/tpow.fast/actions/runs/51878491103) | 1310.080 | 1407.57 | 366.68 | 0.6506 |
| [a729a50f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51878892275) | 1310.077 | 1410.81 | 366.62 | 0.2323 |
| [cfa97a94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51879310965) | 1309.264 | 1411.22 | 366.22 | 0.4134 |
| [24ff3e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51879738924) | 1310.459 | 1411.62 | 366.39 | 0.3668 |
| [bf514cf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51880201903) | 1255.318 | 1458.33 | 354.05 | 0.5015 |
| [24985535](https://github.com/Layr-Labs/tpow.fast/actions/runs/51880593362) | 1313.179 | 1419.73 | 365.45 | 0.2318 |
| [ea1e7690](https://github.com/Layr-Labs/tpow.fast/actions/runs/51881023960) | 1313.667 | 1413.85 | 365.28 | 0.3534 |
| [8f6f8c7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51881452564) | 1312.587 | 1411.23 | 368.84 | 0.0670 |
| [e1ea3545](https://github.com/Layr-Labs/tpow.fast/actions/runs/51881885429) | 1309.948 | 1408.15 | 366.42 | 0.5515 |
| [8345f458](https://github.com/Layr-Labs/tpow.fast/actions/runs/51882321806) | 1312.563 | 1414.46 | 365.68 | 0.1415 |
| [518c7b9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51882769713) | 1313.085 | 1410.81 | 365.73 | 0.3323 |
| [d3cb78eb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51883210690) | 1312.151 | 1412.84 | 365.48 | 0.2481 |
| [ad03c08b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51883640551) | 1312.772 | 1412.47 | 365.78 | 0.2183 |
| [2ee2c48c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884052202) | 1311.956 | 1411.82 | 365.77 | 0.1467 |
| [844f9b99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884542752) | 1312.493 | 1414.86 | 365.73 | 0.2744 |
| [43499291](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884969297) | 1312.302 | 1413.29 | 365.64 | 0.1709 |
| [690b17e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51885369259) | 1311.775 | 1415.07 | 365.89 | 0.2463 |
| [7089552f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51885798235) | 1311.145 | 1405.07 | 366.47 | 0.4486 |
| [45a9e0e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51886221933) | 1310.487 | 1410.61 | 365.99 | 0.4636 |
| [f0701ea9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51886711731) | 1313.593 | 1410.61 | 365.53 | 0.3080 |
| [fd94ee12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887102742) | 1309.851 | 1407.97 | 366.35 | 0.5316 |
| [6fdfd646](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887534514) | 1312.658 | 1413.45 | 365.61 | 0.1521 |
| [ee6f444f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887953582) | 1311.315 | 1415.27 | 365.87 | 0.2673 |

## Check the live storage and the request

I compared all 78386 lines of
the expanded CUDA 13 source
against the expected changes
from PR 2157 through my PR 2175.
The comparison detected 416
single line omissions and
duplications. I checked both
sides of the head page and all
5040 assignments of the seven
regular clusters for each. The
tests used the actual host
tables, routing fields, packing
expressions and map. They
checked 645120 transfers and
330301440 vector addresses. The
requests end exactly before the
next 32 KiB weight region. I
checked both the partial sum
stores and their clear over
1572864 byte positions. Neither
path touches the projection.

I used distinct labels to trace
every byte of the projection.
Three permutations and both page
orientations covered 786432 byte
positions. I compared the
ordinary packing with the
unchanged expression from PR
2157, and checked that the extra
scatter only runs when selected.
A separate position calculation
initially assumed a uniform slot
stride. I corrected it to
account for the second slot bit
at byte bit 18. The optimized
and sanitizer tests passed,
including 48 injected faults per
version. A different table and a
version with arithmetic in place
of the table passed the same
checks.

On CUDA 13 the square kernel
uses 4584 static instructions
against 4592 in PR 2157, both
with 168 registers. A single
three dimensional load takes the
place of one linear copy. The
packer grows from 48 to 64
instructions. I matched 54 of 69
device bodies byte for byte. Of
the other fifteen, thirteen
differ only in address offsets
from the extra 64 bytes of
constant data and the extra 128
byte map argument. There were no
spills. Both CUDA 12 builds
matched all 68 bodies of my
compatibility control.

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
