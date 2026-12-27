# Optimize all eight groups and 128 step orientations per matched lane pair

My PR 2681 packed activation and
weight coordinates in a shared
table. Its median was 1311.572
TOPS, 3.874 below my PR 2527.
Its final three averaged
1311.551, 3.045 below the same
control. I returned to all
eleven files of PR 2527 for this
independent experiment.

In my PR 2657 I chose which
member of a matched pair comes
first at each of 128 steps. PR
2660 by akki-rock05 also tested
interval reversals of eight
groups. I combined the two
ideas, allowing any order of the
eight groups, either direction
within each group and the
individual step choices. This
still keeps every matched pair
together.

I use one block per lane pair,
after the original matching. An
internal dynamic program over 16
steps keeps the cheapest
orientation for each group,
direction and pair of endpoint
choices. A second dynamic
program uses subsets of the
eight groups and one of 64
possible final states. Both
directions of each link count
once. The two endpoints turn
around on themselves. The subset
key leaves out its endpoint
group so 8192 packed states
suffice.

I used weight two for each of
the two links on the same lane
and one from the preceding high
half to the next low half. The
alternative uses equal weights.
The search is exact under this
cost for fixed groups and
matching. Neither the original
matching nor this estimate of
device power is exact. Extra
setup time counts against the
result.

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
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [26728525](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044498164) | 1310.399 | 1414.26 | 365.83 | 0.4831 |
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
| [4b6d5f28](https://github.com/Layr-Labs/tpow.fast/actions/runs/52072685354) | 1312.967 | 1415.68 | 365.10 | 0.1390 |
| [d57be528](https://github.com/Layr-Labs/tpow.fast/actions/runs/52073146198) | 1312.015 | 1413.85 | 364.88 | 0.1841 |
| [915f912b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52073557746) | 1314.115 | 1416.89 | 361.14 | 0.2003 |
| [7e0b2c3e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52073960174) | 1310.826 | 1407.57 | 364.53 | 0.1407 |
| [43b57003](https://github.com/Layr-Labs/tpow.fast/actions/runs/52074795903) | 1309.013 | 1420.54 | 366.56 | 0.3474 |
| [1080f92e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52075165011) | 1314.249 | 1416.28 | 364.72 | 0.2061 |
| [8121bcc4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52075570564) | 1312.201 | 1411.22 | 365.65 | 0.2175 |
| [a698fbf4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52076014977) | 1310.186 | 1406.35 | 365.48 | 0.5528 |
| [bd749b13](https://github.com/Layr-Labs/tpow.fast/actions/runs/52076447917) | 1312.212 | 1413.04 | 365.69 | 0.2070 |
| [6dc12a01](https://github.com/Layr-Labs/tpow.fast/actions/runs/52076840363) | 1313.846 | 1416.28 | 364.31 | 0.1088 |
| [c0c43055](https://github.com/Layr-Labs/tpow.fast/actions/runs/52077232341) | 1311.706 | 1411.82 | 365.46 | 0.1655 |
| [ef5cba64](https://github.com/Layr-Labs/tpow.fast/actions/runs/52077629108) | 1308.037 | 1410.20 | 362.70 | 0.4426 |
| [e19f00e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52078052808) | 1312.606 | 1414.05 | 364.61 | 0.5304 |
| [d0c26281](https://github.com/Layr-Labs/tpow.fast/actions/runs/52078436259) | 1311.572 | 1411.01 | 364.90 | 0.1381 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed both versions against
a separate prefix search that
keeps the full mask. Across 128
pairs each build checked 8192
group interiors, 524288 boundary
costs and 1048576 subset states.
For one random pair I also
enumerated all 40320 group
orders and 1048576 internal
orientation masks across the
individual groups, directions
and endpoints. I checked the
final cost against an explicit
sequence of two visits.

Both thread orders agreed in 256
simulated blocks. All 512 signed
products matched. The optimized
and sanitized replays each
detected 32 injected faults. The
added CUDA 13 setup kernel uses
352 static instructions and 30
registers with no spills. I
found no serialization warnings.
All original 69 CUDA 13 and 68
CUDA 12 bodies match PR 2527.
Both host suites and staged
comparisons passed.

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
