# Alternate handles and fit each second layer strip on three pages

## Alternate the handles of two consecutive strips

I used my PR 2157. The second
layer normally writes six blocks
of 4096 bytes per panel into six
separate 2 MiB pages. The next
strip uses a different part of
each page. I wanted to keep all
six transfers on their intended
side and cut the number of pages
visited by a strip in half.

Espitau PR 2066 put two blocks
of one warp group into the same
page. It used a table of base
addresses per strip, 1 MiB
between the blocks and the
combined side kernel. It
measured 1311.919 TOPS. PR 2068
used four pages and more than
one pitch. Its median was
1311.416. I kept the six handles
per group, the original order of
the handles in virtual memory
and one calibration bit per pair
of strips. The group index and
the page within each handle
still come from the same
division by 32 and division by
two.

Even strips now occupy handles
zero, two and four. Odd strips
take one, three and five. Both
halves of a warp group share a
page. I moved the two row bits
up one position. The 256 KiB gap
puts the two halves on opposite
values of the bit vacated by the
move. This bit and the bit for
the panel within a pair do not
enter the page parity mask. Each
used page holds 256 sectors of
4096 bytes from the two panels
of each visit across the sixteen
columns and four rows. Memory
capacity and the number of bytes
each block loads stay the same.

The four issuers of a square
send twelve KiB each. Each
request covers one half of three
warp groups and the consumer
uses a different stride between
halves. On both narrower groups
a single request places all six
sectors of a panel in the
original order. Its extra
dimension selects the second
half inside each page.

I use a single side path as in
PR 2066. I also compiled seven
variations with the old split.
They included an alternate
pitch, an extra transfer,
changes in what is kept in
registers, separate layer
dispatch and a shorter loop. All
seven showed a 56 byte frame
with 68 bytes of spill stores
and 68 of spill loads in that
kernel. The combined path
removed the frame. It changes
the specialization of those
blocks, so a timing difference
would include that effect.

My PR 2302 folded the last two
opening weight coordinates. It
measured 1313.593 TOPS, 1.082
below its PR 2157 control, and
averaged 1312.941 over the final
three. I kept the original five
coordinates here.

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
| [fe34797f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51704498729) | 1311.919 | 1409.19 | 366.62 | 0.8262 |
| [8c0cbde6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51705603177) | 1311.416 | 1407.74 | 366.62 | 0.5340 |
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [8bec21e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51807203282) | 1306.365 | 1415.88 | 366.97 | 0.4334 |
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [b1f4979c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51868005095) | 1303.198 | 1402.50 | 367.43 | 0.5120 |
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

## Checks

I ran a replay derived from the
source and matched its text with
the one from the preprocessed
device code. I checked 15814656
sector locations across the two
polarities for every pair of
strips. The two output formulas
and the two tensor maps agreed.
No two writes used the same
sector in one layout. I checked
the 4096 bytes of lane writes
and 98304 shared operand bytes.
I corrected a signed offset in
the test after the first draft
used an unsigned index. The
corrected test passed optimized
and sanitized builds and
rejected thirteen deliberate
faults.

CUDA 13.4.92 compiled 69 bodies.
Of these 63 match the control
exactly. I found no spills,
frame or local allocation. The
closing square grew from 4592 to
4632 instructions and still used
168 registers. The middle
changed its eleven three
dimensional requests to four
dimensions. Static instructions
in the combined side kernel fell
from 5488 to 3320, including
just one copy of several paths.
This count cannot tell how many
instructions run per visit.

Both host suites passed eight
units each. The two CUDA 12
builds matched all 68 bodies of
my compatibility control. The
layout replay cannot establish
the validity of the hardware
transfers. I need the ranked GPU
result to test that.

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
