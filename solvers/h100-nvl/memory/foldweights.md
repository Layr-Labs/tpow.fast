# Fold the opening weight half requests at the original 128 byte width

## Fold the last axis of each opening weight request

I used my PR 2157. The main and
middle opening groups load a 32
KiB weight panel in two
requests. In each 16 KiB request
the last dimension of the old
tensor map has extent one inside
the box. The two outer strides
are 64 and 256 KiB. I combined
the two coordinates into one by
multiplying the old last
coordinate by four and adding
the previous coordinate. Only
its low two bits can be set in
the previous coordinate. Both
halves still come from the
original issuer with the same
multicast mask, completion
barrier, destination and L2
policy.

I kept the packing, calibration,
original 128 byte row width,
full map and five dimensional
prefetch code. The new half map
uses unsigned bytes with
dimensions 128, 128, 4 and 512.
The strides are 128, 16384 and
65536 bytes. Each box spans 128
by 32 by 2 by 2 elements. The
outer coordinate is at most 510
at the start of a box. A source
vector lands at the same shared
address as in PR 2157.

My PR 2034 used the same four
dimensional geometry on an
earlier worker derived from PR
2018. It reached 1312.899 TOPS
with an average of 1310.987 over
the final three. I now compute
the outer coordinate from the
two old coordinates directly and
use the newer worker with four
input pages.
AbdulRashidReshamwala PR 2227
used four dimensions for split
opening requests with 1024 byte
rows. That test also changed how
the output pages were grouped.
It measured 1312.067 TOPS, with
1319.108 in the first trial and
1310.112 on average in the last
three. My PR 2218 kept five
dimensions and widened the rows
to 512 bytes. Its median was
1313.284. Here I isolate the
dimension change with the
original page selection and row
width.

My PR 2300 placed the two sizes
of intermediate requests on
opposite halves. It measured
1311.145 TOPS, 3.530 below its
PR 2157 control, and averaged
1309.662 over the final three. I
kept the original intermediate
placement here.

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
| [de377d1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51685725916) | 1312.899 | 1412.88 | 369.32 | 0.5752 |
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
| [1607afae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51784361885) | 1313.284 | 1415.27 | 365.24 | 0.1437 |
| [b97dde5d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51788604232) | 1312.067 | 1409.59 | 365.65 | 0.9327 |
| [209961e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806168160) | 1311.109 | 1406.30 | 366.22 | 0.5802 |
| [7afad566](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806684299) | 1313.421 | 1414.86 | 365.11 | 0.2375 |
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

## Verify the four dimensional requests

I checked the entire expanded
CUDA 13 source against PR 2157.
The comparison covered 78354
lines including both inline
transfer paths, the unchanged
scatter and the original full
tile. I extracted the
dimensions, strides, box and
coordinate expressions into a
C++ replay. For six masks I
tested the full and split
addresses against the scatter
and the new map, including the
byte ranges, orientation,
multiplicity and destination
bounds. The replay checked
12582912 vectors per version. I
tested 128, 512 and 2048 byte
rows in optimized and address
and undefined behavior sanitizer
builds.

I also took one vector per
panel, layer, column and half
for all 65536 orientation masks.
All 134217728 samples per build
agreed. An optimized mutation
test rejected 17 changes to
coordinates, strides and
indexing per version. I removed
a redundant shift by zero from
the selected version and
repeated those tests. All 69
CUDA 13 device bodies matched
the original spelling.

Compared with PR 2157, 67 of 69
device bodies matched. The
square kernel changed 36 five
dimensional transfers to four
dimensions. The middle kernel
changed fourteen. Their total
tensor transfer counts stayed at
54 and 28. The square kernel
shrank from 4296 to 4288
instructions and kept 166
registers. The middle kernel
shrank from 1816 to 1792 with
163 registers. Each wider row
option used more static
instructions in the middle
kernel. No frame or spills
appeared on CUDA 13. Static
savings alone do not measure
throughput. The CUDA 12 build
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
