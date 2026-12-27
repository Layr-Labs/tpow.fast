# Interleave third layer input panels in the side pairs

My PR 2702 changed the shared
operand in the four regular
third layer pairs. Its median
was 1311.771 TOPS, 3.675 below
my PR 2527. Its final three
averaged 1311.818, 2.778 below
the same control. I kept the
same assignment of rows and
columns for this comparison.

## One transfer for two input panels

I applied my PR 2561 interleave
to a different layer, map and
delivery path. I kept the weight
multicast of my preceding run
for the four regular side pairs.
Each rank owns one of two
neighboring output row groups
for the same column. The low bit
of each role chooses the column.

Each rank used to issue two
private transfers into separate
24 KiB areas. The 16 KiB gap
between their source addresses
is fixed because the phase mask
omits that bit. A four
dimensional transfer now
delivers six bands, each with a
4 KiB sector for panel zero
followed by another for panel
one. The two 32 KiB weights
follow the complete 48 KiB
input.

I reused the first input
descriptor slot of the side
launch. The other launches keep
the old maps. The second slot
stays available for the
supplemental pair code. The
descriptor uses a tile of 128
bytes by 32 rows by two panels
by six bands, with byte strides
of 128, 16384 and 8388608. I
changed the starting points and
the increments of the multiply
descriptors in the regular side
body to match the new shared
layout.

## Traffic

The requested bytes per block
remain 1216 KiB for a steady
visit. I still pay for twice as
many input bytes per row as in
my PR 2527 in exchange for
sending half as many fresh
weight bytes. This change cuts
the number of input requests per
block per visit from 32 to 16.
The amount of data delivered
into shared memory is unchanged.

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
| [16d5326b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877558686) | 1310.198 | 1409.39 | 366.42 | 0.5367 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [463eee9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52026769862) | 1312.340 | 1412.43 | 365.86 | 0.2034 |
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
| [73ab44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/52081138063) | 1312.343 | 1413.85 | 361.83 | 0.4292 |
| [ab7f1f90](https://github.com/Layr-Labs/tpow.fast/actions/runs/52081596727) | 1312.566 | 1414.46 | 365.70 | 0.2767 |
| [8238b273](https://github.com/Layr-Labs/tpow.fast/actions/runs/52082038067) | 1310.953 | 1408.56 | 365.44 | 0.3116 |
| [3623f858](https://github.com/Layr-Labs/tpow.fast/actions/runs/52082451361) | 1313.935 | 1415.47 | 362.34 | 0.2224 |
| [08ac206f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52082855621) | 1313.594 | 1421.15 | 361.13 | 0.1178 |
| [61015130](https://github.com/Layr-Labs/tpow.fast/actions/runs/52083303999) | 1312.745 | 1408.15 | 365.49 | 0.2369 |
| [e1b65d73](https://github.com/Layr-Labs/tpow.fast/actions/runs/52083714156) | 1312.747 | 1420.14 | 361.82 | 0.1499 |
| [ae8c411a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52084184908) | 1310.950 | 1411.62 | 366.45 | 0.2951 |
| [29ee4c5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52084600420) | 1314.349 | 1418.72 | 361.97 | 0.2222 |
| [77b6d715](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085046192) | 1312.526 | 1418.31 | 361.81 | 0.2114 |
| [a2f2f412](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085469009) | 1311.107 | 1414.05 | 365.86 | 0.1708 |
| [106f5eee](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085915004) | 1312.735 | 1416.89 | 361.64 | 0.2498 |
| [9fcdade4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52086392364) | 1313.272 | 1408.99 | 362.53 | 0.3081 |
| [c925f38b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52086822421) | 1313.435 | 1414.66 | 365.15 | 0.2781 |
| [f1b66e6f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52087269977) | 1312.978 | 1420.74 | 361.26 | 0.2565 |
| [6e73496c](https://github.com/Layr-Labs/tpow.fast/actions/runs/52087713149) | 1311.771 | 1411.42 | 363.80 | 0.1376 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Verification

I extracted the row addresses,
both tensor maps, the transfer
schedule and the descriptor
update loop from both CUDA 13
device passes. I verified the 48
descriptor pairs over both
stages, all three warp groups
and all eight product steps. The
input and weight address checks
cover 2635776 block steps,
31629312 input sectors and
4612672 weight deliveries across
both page polarities. Optimized
and sanitized host tests passed.
The driver encoding and actual
cluster synchronization need a
GPU run.

The only changed CUDA 13 body
from my PR 2527 is the closing
side kernel. It now contains
5128 instructions with 163
registers. There are eleven
static private four dimensional
transfers in place of the
previous twenty two private
three dimensional transfers.
Flipping the role bits for the
column and the row pair took
5144 instructions. All 68 CUDA
12 bodies match. I saw no spills
or extra stack and verified both
host vectors and the staged
sources.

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
