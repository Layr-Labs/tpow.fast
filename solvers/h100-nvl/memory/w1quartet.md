# Optimize the K8 and K4 assignment for fixed first layer lane pairs

My PR 2650 tested the two
directions before choosing
pairs. Its median was 1312.773
TOPS, 2.673 below my PR 2527.
Its final three averaged
1312.859, 1.738 below the same
control. I returned to all
eleven files of PR 2527 for this
independent experiment.

I kept all 32 input paths, the
same winning K16 matching and
the same orientation of every
pair. This leaves 16 pairs to
place on the low four address
bits. I optimized their
positions across all 128 groups
of the first layer. The two
distances I score are between
lanes that differ by bit three
or bit two. They are the K8 and
K4 terms used in the search in
zereraz PR 2338. This search is
confined to setup.

The 16 positions form four
independent sets of four under
these two bit flips. Each set
has three possible perfect
matchings. The two axes must
select different ones. I charge
twice as much for K8 as for K4
and give K8 the cheapest
matching. My second version
gives both axes equal weight.
For each of the 1820 distinct
sets I keep the best cost and
the two matching indices.

To assign all sixteen pairs I
visit each of the 6435
complementary half pairs. Each
half has 35 ways to divide it
into sets of four. I optimize
each half independently and take
the minimum total. This covers
every partition because each
partition can be grouped into
two halves. Only the cost on
these two axes with fixed K16
pairs is minimized exactly. The
cost is a switching estimate. It
does not measure power or speed.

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
| [a86d4f37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51901698931) | 1313.136 | 1416.08 | 365.66 | 0.2468 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [26728525](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044498164) | 1310.399 | 1414.26 | 365.83 | 0.4831 |
| [5524daef](https://github.com/Layr-Labs/tpow.fast/actions/runs/52052041222) | 1312.545 | 1417.19 | 365.16 | 0.1739 |
| [036e412f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52052478899) | 1312.974 | 1418.51 | 361.49 | 0.2049 |
| [169e275b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52052871617) | 1311.216 | 1413.04 | 365.70 | 0.1132 |
| [3d372e88](https://github.com/Layr-Labs/tpow.fast/actions/runs/52053256305) | 1307.576 | 1411.01 | 362.91 | 0.3926 |
| [5d5ee36a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52053671667) | 1312.930 | 1419.93 | 363.42 | 0.4511 |
| [6acb1a92](https://github.com/Layr-Labs/tpow.fast/actions/runs/52054062946) | 1312.336 | 1413.85 | 365.70 | 0.2574 |
| [6d4343db](https://github.com/Layr-Labs/tpow.fast/actions/runs/52054461324) | 1311.957 | 1420.34 | 362.18 | 0.2011 |
| [0f0d8241](https://github.com/Layr-Labs/tpow.fast/actions/runs/52055003667) | 1307.320 | 1410.81 | 362.54 | 0.6154 |
| [1bbe66b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52055397084) | 1311.722 | 1414.26 | 365.89 | 0.4243 |
| [640caf65](https://github.com/Layr-Labs/tpow.fast/actions/runs/52055797480) | 1311.137 | 1411.42 | 364.38 | 0.2073 |
| [ad958724](https://github.com/Layr-Labs/tpow.fast/actions/runs/52056194646) | 1312.241 | 1418.11 | 361.85 | 0.1867 |
| [b4970ea9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52056702497) | 1314.104 | 1421.15 | 361.94 | 0.2292 |
| [60e982a1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52057095271) | 1312.310 | 1413.85 | 365.16 | 0.1376 |
| [d92e6de7](https://github.com/Layr-Labs/tpow.fast/actions/runs/52057495821) | 1306.865 | 1406.96 | 363.26 | 0.5454 |
| [e4e8fe63](https://github.com/Layr-Labs/tpow.fast/actions/runs/52057882054) | 1313.644 | 1422.57 | 361.03 | 0.4670 |
| [d11f06b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/52058263244) | 1310.065 | 1409.38 | 366.44 | 0.1715 |
| [4824395a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52058646586) | 1310.441 | 1413.45 | 361.99 | 0.5548 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed the extracted 256
thread matcher with C++20
coroutines in two execution
orders over 32 test cases. My
independent reference tries all
24 orders of each set of four
and solves the full 16 element
allocation with a subset
recurrence. The reference checks
751205 combinations for the
larger subsets per case. It
never uses the CUDA subset
ranking or the split into two
halves.

Each build passed all 58240 set
scores, all per thread minima,
the final minimum and all 4096
channel destinations in each
case. I checked the eight
original matchings and 2048
signed dot products of length
4096. The optimized and
sanitized CPU runs caught
fifteen faults per build. A link
fits in 16 bits at 65280. The
maximum cost over all four sets
is 1566720.

Only the CUDA 13 setup matcher
changes from PR 2527. It grows
from 1272 instructions and 40
registers to 1768 and 44 here or
1760 and 44 in the other build.
Reported shared memory rises
from 12288 to 22528 bytes. I saw
no spills and verified the other
68 CUDA 13 bodies and all 68
CUDA 12 bodies, the staged CUDA
12 comparisons, both host suites
and the repository checks. The
extra setup cost still needs
hardware measurement.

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
