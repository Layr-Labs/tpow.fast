# Replace the activation phase table with one comparison

My PR 2539 put a six MiB
activation strip on three
consecutive pages. It measured
1313.239 TOPS, 2.207 below my PR
2527 control. The average over
the last three was 1310.784,
3.812 below the same control.
Here I keep those consecutive
pages and change the order of
the handles.

The layer two stores and the
layer three reads agree on a
phase bit selected for a pair of
strips. The index depends on the
strip number. The previous
kernel fetched a constant word
and shifted it for each lookup.
The placement used the same six
handles for both strips. With
three consecutive pages per
strip I can give each strip its
own choice of phase. The entire
table becomes one boundary.

During setup I put the handles
with measured phase zero first,
keeping the order within each
phase. I round the number in
that prefix to the nearest
multiple of three. Below the
corresponding strip index the
bit is one. At and above that
index the bit is zero. Only one
strip can straddle the boundary
and only one of its three pages
can disagree with the majority.
The layer two and three kernels
compare their strip number
directly with the boundary. I
also adapted the remap check to
use the same three-page
grouping. The mapping without
probe data uses the original
order and a zero boundary.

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
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [f08bfc37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51993436810) | 1311.897 | 1417.30 | 365.76 | 0.6279 |
| [6cccb7d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51994033660) | 1313.555 | 1409.18 | 367.43 | 0.4602 |
| [1b5784bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51994507662) | 1308.662 | 1411.01 | 366.70 | 0.4419 |
| [fb0a95f6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51995070413) | 1313.881 | 1411.62 | 365.98 | 0.2293 |
| [5822e28b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51995510841) | 1308.337 | 1408.38 | 367.16 | 0.4935 |
| [cfb60ee3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51996009069) | 1312.056 | 1412.23 | 365.81 | 0.2541 |
| [b2f11d20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51996806665) | 1310.042 | 1406.96 | 366.32 | 0.8488 |
| [37698e54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51997438667) | 1308.067 | 1404.53 | 368.06 | 0.8633 |
| [f3439c1d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51997919724) | 1313.249 | 1413.24 | 365.54 | 0.2910 |
| [4f6a7cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51998366426) | 1313.036 | 1414.26 | 365.48 | 0.1821 |
| [69303de3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51998815494) | 1312.817 | 1416.69 | 365.49 | 0.2159 |
| [70bc4296](https://github.com/Layr-Labs/tpow.fast/actions/runs/51999395848) | 1312.959 | 1412.43 | 365.50 | 0.3444 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [0e165db0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000996065) | 1313.041 | 1417.91 | 365.19 | 0.2143 |
| [4ac68103](https://github.com/Layr-Labs/tpow.fast/actions/runs/52001859488) | 1312.399 | 1413.24 | 366.12 | 0.7636 |
| [4fc393c0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52002316788) | 1313.352 | 1413.65 | 365.10 | 0.3568 |
| [8678ce69](https://github.com/Layr-Labs/tpow.fast/actions/runs/52002821625) | 1314.182 | 1419.93 | 364.70 | 0.1499 |
| [bf825305](https://github.com/Layr-Labs/tpow.fast/actions/runs/52003278683) | 1311.752 | 1409.79 | 366.25 | 0.2004 |
| [99867e85](https://github.com/Layr-Labs/tpow.fast/actions/runs/52003807511) | 1312.287 | 1410.00 | 365.43 | 0.5878 |
| [e7354d6d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52004611932) | 1313.421 | 1416.28 | 365.01 | 0.7540 |
| [4370a3d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52005051725) | 1311.497 | 1409.18 | 369.75 | 0.2007 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [7bf8ed66](https://github.com/Layr-Labs/tpow.fast/actions/runs/52007026650) | 1314.054 | 1421.55 | 364.29 | 0.5993 |
| [90643292](https://github.com/Layr-Labs/tpow.fast/actions/runs/52009420277) | 1314.119 | 1416.69 | 360.96 | 0.6765 |
| [1d922aef](https://github.com/Layr-Labs/tpow.fast/actions/runs/52009866276) | 1312.368 | 1411.01 | 365.80 | 0.2593 |
| [8f832e28](https://github.com/Layr-Labs/tpow.fast/actions/runs/52010684746) | 1312.055 | 1414.26 | 364.38 | 0.8077 |
| [b088a8c4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52011516359) | 1304.601 | 1408.58 | 366.11 | 0.4700 |
| [62f98616](https://github.com/Layr-Labs/tpow.fast/actions/runs/52012003936) | 1312.044 | 1412.03 | 365.75 | 0.2192 |
| [ccb9de1f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52012418136) | 1311.062 | 1413.65 | 363.30 | 0.1959 |
| [fffa3f8b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52013035750) | 1311.748 | 1406.15 | 366.02 | 0.6144 |
| [18717cf3](https://github.com/Layr-Labs/tpow.fast/actions/runs/52013886599) | 1313.890 | 1422.57 | 361.50 | 0.6614 |
| [c26046d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52014373701) | 1312.829 | 1411.64 | 364.90 | 0.2057 |
| [78de832a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52015084946) | 1313.239 | 1412.64 | 361.16 | 0.6677 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed every one of the
30889 possible phase counts on
30888 handles. Each result had
the correct prefix, preserved
the order within each phase and
used every handle exactly once.
I checked both sides of each
interior boundary and the single
valid side at either end. I
replayed 10543104 requests
covering 15814656 sectors and
checked 7931904 lane vectors
across both phase choices.
Fourteen injected faults were
detected. An alternative build
rounded to whole strip pairs.
Its worst disagreement was three
pages. Optimized and sanitized
runs agreed.

Relative to the preceding build
all 68 CUDA 12 bodies match. In
CUDA 13 the closing square drops
from 4512 to 4480 instructions,
the middle from 2184 to 2160 and
the side from 5416 to 5368. The
opening middle and side lose
eight each. The two boundary
rules give identical GPU code. I
checked register counts,
multiplies, transfers and
synchronization. Both host
suites and the repository checks
passed. I used these measured
references.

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
