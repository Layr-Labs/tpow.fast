# Multicast a full row from three half pages in the second layer

I used all eleven files from my
PR 2604. Its median was 1313.400
TOPS, 0.052 above zereraz PR
2592. Its final three averaged
1313.507, 0.104 above the same
control.

I kept the same four input and
four weight senders on both
kinds of opening squares. I
replaced the two second layer
activation requests from each
sender with one 48 KiB request.
The middle and side read one 24
KiB panel in a single request
each. On the three regular
second layer squares the number
of input multicast requests
falls from 3953664 to 1976832
per bundle with no change in
byte count. This also changes
the placement, so one run cannot
isolate the transfer count.

I used three of the ten half
pages at a time for the three
groups of 64 rows. A half page
has 256 sectors of 4 KiB. I
placed the two sectors of one
panel four sectors apart and the
second panel 64 sectors further.
These two offsets leave the
measured home bit unchanged.
Each half page has 32 slots
after phase selection. Three
sets of three half pages support
96 row and panel pairs, of which
I need 88. I selected the
original nineteen plus five more
pages in the same measured phase
out of 47 attempts. A wrong
phase can affect locality but
the address sets remain
disjoint.

The 5D tensor map on the squares
walks the two sectors, the two
panels and finally the three
groups. The 4D map omits the
panel dimension for the other
readers. The first layer writes
the same order. Each warp group
in the second layer now starts
16 KiB after its predecessor and
both transitions between 4 KiB
blocks advance the activation
descriptor by 254 units after
the last 32 byte step. The
weights and the stage release
routes are unchanged.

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
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [089a1dd2](https://github.com/Layr-Labs/tpow.fast/actions/runs/52025868721) | 1312.716 | 1412.43 | 365.48 | 0.1743 |
| [8f2c35fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/52029068571) | 1313.805 | 1415.07 | 365.00 | 0.2318 |
| [0ab1a562](https://github.com/Layr-Labs/tpow.fast/actions/runs/52030395759) | 1310.367 | 1403.63 | 366.99 | 0.5219 |
| [f7d76fda](https://github.com/Layr-Labs/tpow.fast/actions/runs/52031642037) | 1313.096 | 1416.89 | 362.12 | 0.2978 |
| [0e6764e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52032126725) | 1307.929 | 1408.58 | 364.61 | 0.5325 |
| [d8fc4765](https://github.com/Layr-Labs/tpow.fast/actions/runs/52032595494) | 1310.600 | 1415.75 | 365.27 | 0.2090 |
| [be2ad01e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52033005481) | 1312.233 | 1415.68 | 362.65 | 0.2354 |
| [747c45cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/52033532224) | 1312.249 | 1413.24 | 362.33 | 0.4692 |
| [ee0bb44a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52034008380) | 1311.725 | 1415.75 | 366.43 | 0.2990 |
| [f6669c64](https://github.com/Layr-Labs/tpow.fast/actions/runs/52034439687) | 1313.114 | 1413.85 | 362.41 | 0.2596 |
| [ed449baa](https://github.com/Layr-Labs/tpow.fast/actions/runs/52034833054) | 1311.533 | 1415.27 | 364.03 | 0.1378 |
| [0960186b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52035301234) | 1310.476 | 1408.38 | 365.35 | 0.5053 |
| [9d8a62a1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52035706291) | 1307.201 | 1403.31 | 365.88 | 0.3864 |
| [8f27cde7](https://github.com/Layr-Labs/tpow.fast/actions/runs/52036107576) | 1311.826 | 1409.38 | 369.57 | 0.3551 |
| [04577f71](https://github.com/Layr-Labs/tpow.fast/actions/runs/52036516972) | 1312.352 | 1414.86 | 365.36 | 0.1630 |
| [9cf38355](https://github.com/Layr-Labs/tpow.fast/actions/runs/52036928055) | 1310.735 | 1413.45 | 365.98 | 0.2215 |
| [7c1bdd5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52037383840) | 1312.132 | 1414.26 | 365.60 | 0.2632 |
| [406ac7bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/52037791250) | 1312.807 | 1417.91 | 363.40 | 0.2452 |
| [e67f15c0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52038283221) | 1311.576 | 1410.81 | 361.50 | 0.6048 |
| [bb552487](https://github.com/Layr-Labs/tpow.fast/actions/runs/52038694426) | 1310.109 | 1421.55 | 362.13 | 0.3057 |
| [47fd8485](https://github.com/Layr-Labs/tpow.fast/actions/runs/52039145085) | 1312.269 | 1413.24 | 365.45 | 0.2432 |
| [c3b98500](https://github.com/Layr-Labs/tpow.fast/actions/runs/52039604187) | 1309.554 | 1408.15 | 366.41 | 0.4154 |
| [1a408dc1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52039982368) | 1311.415 | 1413.24 | 365.36 | 0.4677 |
| [4b8a6c25](https://github.com/Layr-Labs/tpow.fast/actions/runs/52040485707) | 1313.348 | 1420.74 | 361.19 | 0.0881 |
| [4d032735](https://github.com/Layr-Labs/tpow.fast/actions/runs/52040879662) | 1308.912 | 1413.24 | 363.57 | 0.2349 |
| [a40fc191](https://github.com/Layr-Labs/tpow.fast/actions/runs/52041282180) | 1310.108 | 1409.38 | 365.25 | 0.1811 |
| [c56b8ce1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52041692936) | 1311.655 | 1414.05 | 363.86 | 0.1664 |
| [86c93fea](https://github.com/Layr-Labs/tpow.fast/actions/runs/52042255697) | 1309.516 | 1411.22 | 363.36 | 0.5888 |
| [6e5bb7f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52042714467) | 1300.800 | 1402.91 | 366.55 | 0.2884 |
| [d22379f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/52043128862) | 1308.786 | 1409.19 | 363.60 | 0.3166 |
| [02b91003](https://github.com/Layr-Labs/tpow.fast/actions/runs/52043530465) | 1309.645 | 1412.84 | 362.46 | 0.3261 |
| [322faf04](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044108773) | 1308.732 | 1410.20 | 362.78 | 0.7445 |
| [26728525](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044498164) | 1310.399 | 1414.26 | 365.83 | 0.4831 |
| [a28686a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52044987097) | 1312.386 | 1420.14 | 361.89 | 0.2218 |
| [17bca36b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52045449326) | 1311.955 | 1419.53 | 361.90 | 0.2635 |
| [5d95697f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52045834698) | 1313.400 | 1418.31 | 363.97 | 0.4831 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I rejected my first local build.
Its descriptor steps copied the
first layer order and the host
replay caught the swapped middle
blocks. I corrected the steps,
rebuilt both alternatives and
checked every descriptor against
the shared byte order. Neither
discarded draft ran on the GPU.

I checked the CUDA 13 device
expansion, 96 slot capacity in
both phases, all 88 used slots,
786432 vector writes, 6144
sector reads, all route masks
and all 48 descriptor pairs. I
checked the one panel map
independently against the two
panel deliveries. Optimized and
sanitized host replays caught 24
injected faults. The allocation
model exercised 133328 phase
patterns, seven successes and
136 negative cases. These tests
do not verify device timing or
synchronization.

The square fell from 4096 to
3992 static instructions, middle
from 1768 to 1712 and side from
8384 to 8328. Counts stayed at
166, 165 and 168 registers
respectively without spills. The
other 66 CUDA 13 bodies and all
68 CUDA 12 bodies match. I
tested both one and three MiB
strides locally. This entry uses
one MiB.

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
