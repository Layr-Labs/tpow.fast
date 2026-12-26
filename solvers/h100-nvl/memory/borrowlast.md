# Share the last acquire in the first three layers through the existing barrier

## Pass the final input through the existing stagger

My PR 2390 used one polling warp
per group for the first fifteen
steps of the opening square. It
measured 1314.200 TOPS, 0.475
below its PR 2157 control, and
averaged 1314.174 over the final
three. I restored all PR 2157
polls in those steps for this
test.

In each routed square of the
first three layers, group two
already acquires input fifteen.
It issues the matrix
instructions before it arrives
at named barrier four. Group one
synchronizes with that arrival
before issuing its own matrix
instructions. I use that order
to remove the redundant input
wait from the four warps in
group one on the last step. All
128 lanes in group two still
wait, and the 256-thread barrier
still includes all of group one
and group two. The successful
acquire precedes the arrival.
Group one crosses the matching
synchronization before consuming
the tile. I reviewed this order
against the [PTX
reference](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html).

This changes no named barrier
counts. Group zero, including
the elected issuer, keeps its
prior instructions for the last
step. I left the closing layer
alone because some of its phases
use a different arrival. Reset,
reuse votes and the original
matrix fences remain in place.
The code selects the change only
for the routed CUDA 13 build
with a final stagger at step
fifteen. I want to see whether
removing a polling loop from the
waiting group helps with the
transition to the output work.

I compared the following ranked
measurements.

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
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [b88a25df](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908412971) | 1311.463 | 1410.00 | 367.28 | 0.5155 |
| [9cecdd3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908821188) | 1311.091 | 1412.67 | 366.13 | 0.2170 |
| [b07d49f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51910846014) | 1310.620 | 1402.09 | 369.12 | 0.8854 |
| [1e0088c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51911280843) | 1313.267 | 1415.07 | 366.05 | 0.2442 |
| [eac03943](https://github.com/Layr-Labs/tpow.fast/actions/runs/51911806444) | 1308.388 | 1408.99 | 366.76 | 0.5651 |
| [bc65acc9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51912197272) | 1313.183 | 1412.64 | 365.35 | 0.2188 |
| [cfaf2fcd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51912691860) | 1308.225 | 1404.53 | 366.31 | 0.7001 |
| [fe2f8e9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913114925) | 1312.252 | 1411.85 | 366.18 | 0.3086 |
| [f93180d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913532254) | 1304.044 | 1403.31 | 367.47 | 0.2762 |
| [66c1f1d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913953319) | 1313.113 | 1410.21 | 366.02 | 0.5737 |
| [1c2e8ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51914398149) | 1313.016 | 1413.65 | 365.78 | 0.2556 |
| [83e739fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51914833580) | 1313.311 | 1414.66 | 365.12 | 0.2212 |
| [3ea3bc2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51915487443) | 1311.715 | 1416.89 | 365.91 | 0.4146 |
| [eabdb0df](https://github.com/Layr-Labs/tpow.fast/actions/runs/51915957514) | 1313.302 | 1411.82 | 365.79 | 0.3535 |
| [c74e33d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51916367465) | 1313.182 | 1410.20 | 365.69 | 0.5093 |
| [47f631a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51916749819) | 1312.498 | 1414.05 | 365.74 | 0.2657 |
| [365e8b2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51917154916) | 1313.541 | 1409.80 | 365.94 | 0.2512 |
| [13f33436](https://github.com/Layr-Labs/tpow.fast/actions/runs/51917555785) | 1312.702 | 1416.37 | 365.50 | 0.1227 |
| [91a062ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51917996178) | 1305.061 | 1409.38 | 367.30 | 0.5479 |
| [fb6a96e8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51918395086) | 1313.684 | 1413.24 | 365.42 | 0.1894 |
| [904c4633](https://github.com/Layr-Labs/tpow.fast/actions/runs/51918764767) | 1312.979 | 1418.92 | 365.34 | 0.1959 |
| [d5c3be14](https://github.com/Layr-Labs/tpow.fast/actions/runs/51919203954) | 1313.235 | 1416.08 | 365.39 | 0.3257 |
| [4c9d5e43](https://github.com/Layr-Labs/tpow.fast/actions/runs/51919633370) | 1311.731 | 1411.85 | 366.43 | 0.4404 |
| [79338c14](https://github.com/Layr-Labs/tpow.fast/actions/runs/51920046593) | 1309.056 | 1402.09 | 367.31 | 0.6482 |
| [87c5f30b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51920461337) | 1307.465 | 1403.92 | 367.29 | 0.4441 |
| [c15641a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51920892404) | 1313.414 | 1418.31 | 365.33 | 0.1376 |
| [4b075e0c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51921320978) | 1311.649 | 1415.47 | 366.04 | 0.2319 |
| [54186b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51921742968) | 1310.884 | 1412.23 | 366.22 | 0.5677 |
| [871e2cfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51922154037) | 1301.174 | 1407.16 | 367.62 | 0.4728 |
| [9cda9ee5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51922579044) | 1312.526 | 1412.23 | 365.83 | 0.2258 |
| [0217c6e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51922991534) | 1313.086 | 1411.62 | 368.40 | 0.1562 |
| [ec289279](https://github.com/Layr-Labs/tpow.fast/actions/runs/51923411753) | 1312.440 | 1411.01 | 366.61 | 0.2809 |
| [3e6e82fe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51923824658) | 1311.715 | 1407.77 | 366.86 | 0.4931 |
| [ab6cc01a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51924241235) | 1312.784 | 1413.45 | 365.53 | 0.2407 |
| [30aea355](https://github.com/Layr-Labs/tpow.fast/actions/runs/51924745422) | 1314.200 | 1419.53 | 364.89 | 0.2470 |
| [f4579d60](https://github.com/Layr-Labs/tpow.fast/actions/runs/51925129305) | 1312.882 | 1412.84 | 365.70 | 0.2923 |

## Checks

I tested the opening square
alone and together with the
third layer. I reconstructed
both predicates from all sixteen
opening and ten third-layer
macro expansions. I exercised
both roles over 10296 visits
each. The combined version skips
2635776 individual waits across
the two sweeps. I checked the
ready, reader and reuse
dependencies in a graph with
seven lengths and two orders of
visiting ready events. The model
traced 1526784 events, 872448
readiness checks and 1184832
required retirements. Both
optimized and sanitized runs
agreed and the model detected
thirteen injected faults. This
establishes the intended order
in the model. Actual progress
and performance need the GPU.

I checked two source edits and
ten regions in each CUDA 13
expansion. The opening square
still has 4296 instructions with
166 registers. The other changed
body drops from 4592
instructions to 4584 with the
same 168 registers. Both
preserve the matrix instruction
sequence, transfer count and
named barrier count. I found no
spills, frame or local-memory
traffic in the CUDA 13 build. I
chose the combined version
because the extra change reduced
the instruction count without
increasing the register budget.
I verified both host suites and
all 68 CUDA 12 bodies against PR
2157 and the staged build.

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
