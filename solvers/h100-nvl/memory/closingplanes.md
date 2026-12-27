# Place the two closing matrices and the first input in a common phase

I used all eleven source files
from my PR 2594. Its median was
1310.108 TOPS, 0.554 above my PR
2590. Its final three averaged
1310.324, 0.518 above the same
control.

I wanted to separate the cost of
the new transfer geometry from
the cost of reading a linear
allocation on both sides of the
processor. I extended the first
input allocation to select
nineteen of thirty seven
measured pages of one phase. The
first three still hold the
input. Sixteen pages hold a
second copy of the closing
matrices.

Each weight sector has 4096
bytes. Three panel bits and four
column bits select two adjacent
sectors. A parity calculation on
those bits and the measured
phase selects the sector for W4.
W3 takes its neighbor. Panel bit
one selects the lower or upper
group of sixteen planes. Bit
zero selects one of the two
consecutive panels. Each plane
is one MiB.

I extended the existing opening
packer by 8192 blocks. Its
original half still writes the
two opening arrays. The
additional half reads the
permuted closing matrices on the
same stream and writes all 32
MiB exactly once. The normal
weight map reads sixteen sectors
at a time. A second map reads
four sectors for each half of a
split fourth layer panel. The
projection still borrows the
last eight KiB of the second
input and the supplemental paths
still use the original arrays.

I kept the number and
destination of the returns, and
the same logical panels in both
stage slots. To avoid spills I
reduced the number of early bias
pairs on the closing squares
from ten and five to eight and
three. This changes two
variables together so I cannot
attribute a result to page
placement alone.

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
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [cb8e3a01](https://github.com/Layr-Labs/tpow.fast/actions/runs/52023843187) | 1311.894 | 1411.42 | 365.93 | 0.0926 |
| [089a1dd2](https://github.com/Layr-Labs/tpow.fast/actions/runs/52025868721) | 1312.716 | 1412.43 | 365.48 | 0.1743 |
| [89eb93a1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52027178924) | 1312.518 | 1413.85 | 362.39 | 0.2095 |
| [d17c50e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/52027659844) | 1312.512 | 1409.59 | 365.33 | 0.6489 |
| [0b209a92](https://github.com/Layr-Labs/tpow.fast/actions/runs/52028071856) | 1312.119 | 1419.12 | 361.50 | 0.2138 |
| [1b4d0a22](https://github.com/Layr-Labs/tpow.fast/actions/runs/52028542055) | 1312.790 | 1416.49 | 363.65 | 0.2630 |
| [8f2c35fb](https://github.com/Layr-Labs/tpow.fast/actions/runs/52029068571) | 1313.805 | 1415.07 | 365.00 | 0.2318 |
| [f3870a91](https://github.com/Layr-Labs/tpow.fast/actions/runs/52029489767) | 1311.635 | 1417.70 | 361.88 | 0.1447 |
| [e476ad85](https://github.com/Layr-Labs/tpow.fast/actions/runs/52029914873) | 1312.607 | 1416.49 | 361.65 | 0.2542 |
| [0ab1a562](https://github.com/Layr-Labs/tpow.fast/actions/runs/52030395759) | 1310.367 | 1403.63 | 366.99 | 0.5219 |
| [395b0273](https://github.com/Layr-Labs/tpow.fast/actions/runs/52030811357) | 1311.624 | 1415.75 | 365.94 | 0.2801 |
| [98d7d8c3](https://github.com/Layr-Labs/tpow.fast/actions/runs/52031257227) | 1310.635 | 1413.45 | 366.44 | 0.2420 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed 132478 phase
selections and checked seven
successful and 111 failed setups
with a model of the page and
handle operations. I checked
12582912 packed vector writes
and the matching reads, 3072
full transfers and 6144 split
checks. I also checked all 256
bias word offsets for both
register counts, both stage
slots, all three warp groups and
the resident and split steps.
The address, control and routing
tests detected all 112 modeled
faults. Both optimized and
sanitized replays passed.

Against the direct parent, four
CUDA 13 bodies changed. The side
went from 5128 to 5224
instructions at 163 registers
and the middle from 2192 to 2336
at 155. The closing square grew
from 4560 to 4720 at 168, with
two static split copies now
using tensor maps. The packing
kernel grew from 64 to 104 at
20. The signed tensor counts
stayed fixed with no spills in
this version. I excluded earlier
drafts with spills. I compared
all 68 CUDA 12 bodies before and
after staging, checked the
repository and ran both host
vector suites. This does not
establish synchronization or
speed on the device.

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
