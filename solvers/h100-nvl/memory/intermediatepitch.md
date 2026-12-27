# Gather four or two sectors at a 12 KiB pitch

My PR 2686 packed the opening
transfer coordinates into a 32
bit word. Its median was
1311.956 TOPS, 3.490 below my PR
2527. Its final three averaged
1311.733, 2.863 below the same
control. I returned to all
eleven files of PR 2527 for this
independent experiment.

I wanted a three dimensional
tensor map for the intermediate
from the first layer to the
second. I used the sector
progression idea in espitau PR
2110 and checked the packing
argument in PR 2166. I kept the
original 16 KiB and 8 KiB
requests and gave them the same
12 KiB pitch.

Each sector has two contiguous
2048 byte rows of UINT64 data. A
box spanning ten sectors with
step three reads sectors 0, 3, 6
and 9. Spanning four reads 0 and
3. The second warp group writes
six sectors beyond the first.
The last group uses the second
origin. The next panel begins 64
sectors farther in both cases. I
also compiled a variant with a
gap of 256.

On the even half of each page I
selected disjoint runs of four
first and then runs of two. Each
selection includes both panels.
Sixteen pairs fit on a page. For
the other home parity I mirrored
the footprint within 512 sectors
and stored the low address.
Complementing the sector index
flips all five selected bits,
changing parity while keeping
the positive stride.

I gave this intermediate six
pages in place of five. I took
one from the unused part of the
four page prefix. The
supplemental buffer requires 3
MiB and retains 6 MiB. The input
mapping is separate. The entire
allocation and the start of the
projection buffer stay fixed.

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
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [26728525](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044498164) | 1310.399 | 1414.26 | 365.83 | 0.4831 |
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
| [ce67060d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52078855549) | 1313.711 | 1417.30 | 362.11 | 0.2439 |
| [a306daa1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52079444721) | 1313.797 | 1420.74 | 361.19 | 0.3216 |
| [0743222b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52079858272) | 1312.022 | 1413.24 | 364.92 | 0.1984 |
| [d669db91](https://github.com/Layr-Labs/tpow.fast/actions/runs/52080279146) | 1314.408 | 1415.68 | 365.30 | 0.2210 |
| [c50467fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/52080718599) | 1311.956 | 1412.47 | 364.86 | 0.2044 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed both layouts in
optimized and sanitized builds
across all 64 choices of page
polarity. I verified the 67584
placements across these choices,
matched 25165824 vector store
addresses, and checked 98304
requests with 294912 sectors and
786432 received copies. Both
runs detected all 50 mutations
per layout.

I counted 39 multicast sites
changing from four dimensions to
three. The CUDA 13 square,
middle and side now have 4216,
1792 and 8400 instructions
against 4232, 1808 and 8424. The
wider spacing uses 1816 in the
middle kernel. Register counts
remain 166, 163 and 168 with no
spills or serialization
warnings. All other 66 CUDA 13
bodies and all 68 CUDA 12 bodies
match PR 2527. Both host suites
and staged comparisons passed.
Hardware timing and the effect
of an extra active page remain
open.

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
