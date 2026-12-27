# Choose all first layer directions before pairing channels

My PR 2667 used a reflected
panel order. Its median was
1312.693 TOPS, 2.753 below my PR
2527. Its final three averaged
1312.915, 1.682 below the same
control. I started this change
from my PR 2657.

PR 2657 selected pairs of first
layer channel paths before
optimizing the orientations of
the 128 positions in each pair.
A pair with a good low to high
distance can still be expensive
across steps. I wanted to expose
the full transition cost to the
matching algorithm.

I arranged the 496 unordered
pairs of 32 paths into 31 rounds
of 16 disjoint pairs. One path
plays the pivot and the other 30
are symmetric about it modulo
31. For each pair I solve the
two level dynamic program of my
parent. The first level fixes
both end bits of each block of
16 positions and minimizes the
interior. The second joins all
eight blocks, including the two
transitions between visits. I
divide the joint cost by twice
the sum of the weights with
integer rounding. The matched
paths are then solved once more
to emit the orientations.

The submitted coefficients are
four for the distance inside a
position, two on each of the two
rails between positions and one
for the high to low transition.
The alternate uses two inside
the position. The normalized
price is at most 32640. The
endpoint calculation is exact
for this model. The matching
itself keeps the original eight
heuristic starts and local
moves. The model uses byte
distances as a proxy for
switching. I expect extra work
at setup.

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
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [26728525](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044498164) | 1310.399 | 1414.26 | 365.83 | 0.4831 |
| [b4970ea9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52056702497) | 1314.104 | 1421.15 | 361.94 | 0.2292 |
| [5881b61d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52059023702) | 1076.025 | 1628.74 | 358.13 | 0.4949 |
| [476e27e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52059401506) | 1311.574 | 1417.50 | 361.30 | 0.2764 |
| [2ef5c623](https://github.com/Layr-Labs/tpow.fast/actions/runs/52059761826) | 1312.963 | 1414.86 | 363.03 | 0.1746 |
| [244265ce](https://github.com/Layr-Labs/tpow.fast/actions/runs/52060138394) | 1311.995 | 1412.64 | 364.29 | 0.1641 |
| [ace2c719](https://github.com/Layr-Labs/tpow.fast/actions/runs/52060518944) | 1313.172 | 1419.32 | 361.76 | 0.1225 |
| [95010f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52060944433) | 1312.516 | 1411.22 | 362.90 | 0.2673 |
| [e124c580](https://github.com/Layr-Labs/tpow.fast/actions/runs/52061346273) | 1314.470 | 1417.30 | 364.94 | 0.2126 |
| [e1ad1e09](https://github.com/Layr-Labs/tpow.fast/actions/runs/52061738559) | 1311.651 | 1412.47 | 364.08 | 0.1487 |
| [ff4812a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/52062192449) | 1312.079 | 1411.22 | 365.45 | 0.2291 |
| [c8e86c43](https://github.com/Layr-Labs/tpow.fast/actions/runs/52062589124) | 1312.281 | 1416.89 | 365.41 | 0.2513 |
| [a8809984](https://github.com/Layr-Labs/tpow.fast/actions/runs/52062944943) | 1283.201 | 1427.09 | 354.30 | 0.4392 |
| [39a9c3aa](https://github.com/Layr-Labs/tpow.fast/actions/runs/52063337698) | 1312.652 | 1423.78 | 361.58 | 0.2406 |
| [6081eb33](https://github.com/Layr-Labs/tpow.fast/actions/runs/52063733616) | 1311.369 | 1413.04 | 365.10 | 0.1120 |
| [2d0aca76](https://github.com/Layr-Labs/tpow.fast/actions/runs/52064105771) | 1312.565 | 1415.47 | 362.29 | 0.1553 |
| [4abf5478](https://github.com/Layr-Labs/tpow.fast/actions/runs/52064489335) | 1312.947 | 1414.46 | 361.86 | 0.1789 |
| [9723a82b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52064870252) | 1312.773 | 1413.85 | 365.78 | 0.3001 |
| [79ec0722](https://github.com/Layr-Labs/tpow.fast/actions/runs/52065256535) | 1312.075 | 1412.03 | 362.20 | 0.4657 |
| [6845a04b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52065640417) | 1313.766 | 1409.39 | 366.07 | 0.5171 |
| [e5a96614](https://github.com/Layr-Labs/tpow.fast/actions/runs/52065983086) | 1311.727 | 1409.59 | 366.00 | 0.1699 |
| [fd91c161](https://github.com/Layr-Labs/tpow.fast/actions/runs/52066405961) | 1313.243 | 1421.96 | 361.56 | 0.5431 |
| [15dfdd8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52066848592) | 1184.666 | 1531.65 | 362.40 | 0.2661 |
| [53a0eeaf](https://github.com/Layr-Labs/tpow.fast/actions/runs/52067259165) | 1314.515 | 1420.54 | 361.29 | 0.2215 |
| [195b1ecc](https://github.com/Layr-Labs/tpow.fast/actions/runs/52067647070) | 1311.889 | 1411.82 | 365.73 | 0.1092 |
| [e10f6c9c](https://github.com/Layr-Labs/tpow.fast/actions/runs/52068027114) | 1313.065 | 1414.05 | 363.49 | 0.1687 |
| [953e9ae6](https://github.com/Layr-Labs/tpow.fast/actions/runs/52068450688) | 1311.356 | 1411.62 | 365.80 | 0.3881 |
| [83f948bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/52069059423) | 1311.208 | 1409.39 | 363.40 | 0.7877 |
| [86154979](https://github.com/Layr-Labs/tpow.fast/actions/runs/52069470652) | 1312.641 | 1420.34 | 361.67 | 0.3225 |
| [408e03a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52069900450) | 1313.546 | 1416.49 | 361.79 | 0.2614 |
| [526a6edf](https://github.com/Layr-Labs/tpow.fast/actions/runs/52070293417) | 1311.049 | 1406.96 | 366.15 | 0.3049 |
| [f7075fdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/52070668899) | 1311.202 | 1411.62 | 363.77 | 0.2195 |
| [61c5bd91](https://github.com/Layr-Labs/tpow.fast/actions/runs/52071100567) | 1312.838 | 1414.05 | 364.98 | 0.3465 |
| [22403602](https://github.com/Layr-Labs/tpow.fast/actions/runs/52071482884) | 1311.699 | 1412.43 | 362.99 | 0.3184 |
| [b7a318f6](https://github.com/Layr-Labs/tpow.fast/actions/runs/52072273950) | 1312.693 | 1418.72 | 362.93 | 0.4294 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed the extracted 256
threads in two different
execution orders over 32
synthetic cases. The controls
include identical and maximum
distances, alternating values,
ties and symmetric random
inputs. A backward calculation
checked all 15872 pair prices
per execution order. For the
selected pairs I checked all
33554432 endpoint assignments,
the orientation bits, the
identity bound, all 4096
channels and 2048 signed dot
products. The optimized and
sanitized runs each detected 18
mutations.

Only the CUDA 13 setup matcher
changes from PR 2657. It uses
1928 instructions and 48
registers instead of 1912 and
64. Static shared memory stays
at 16384 bytes. The other 68
CUDA 13 bodies and all 68 CUDA
12 bodies match PR 2527. The
CUDA 13 versions have no spills
or serialization warnings. Both
host suites, staged builds and
CPU replays passed.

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
