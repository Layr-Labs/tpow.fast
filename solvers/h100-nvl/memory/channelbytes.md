# Choose the input channel order independently

## Choose the input order independently of the first layer rows

My PR 2400 packed the output
with three dependent byte
operations. It measured 1309.928
TOPS, 4.747 below its PR 2157
control, and averaged 1308.564
over the final three. I restored
the PR 2157 packing tree for
this test.

PR 2157 uses one channel order
for two jobs. It arranges rows
of the first layer and input
channels of the second layer. I
preserve that row schedule. For
each of sixteen output tiles,
four lane positions and four
quarters, I let the last
existing byte permutation choose
among all 24 orders. It selects
among the four top bytes already
available from the two input
pairs. A second layer copy reads
the same four indices in the
same order. Their integer inner
product is unchanged. The
ordinary tail retains its own
weights.

For each choice, the changing
channels occupy offsets 0, 1, 8
and 9 in each of four
consecutive groups of sixteen. A
common order preserves K4 and K8
costs exactly. The K16 and both
K32 neighbors lie on the
opposite side of the partition
between lane positions one and
two and positions zero and
three. The first launch chooses
orders for one and two from
canonical data. The next launch
updates zero and three against
those fixed neighbors. No block
reads another concurrent writer.
An unavailable cost table gives
identity everywhere. The
ordering uses the valid forward
links from the final four-color
pass and omits the seams.

I compared the following
verified runs. The last three
trials of PR 2404 averaged
1313.449. Its declared
initialization wait makes a
direct attribution difficult. My
implementation leaves
initialization timing alone.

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
| [ce4de6a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51925777173) | 1312.208 | 1416.08 | 365.25 | 0.4337 |
| [1f87c768](https://github.com/Layr-Labs/tpow.fast/actions/runs/51926189731) | 1313.060 | 1414.26 | 365.81 | 0.1647 |
| [36fcb67f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51926644333) | 1283.423 | 1441.52 | 354.56 | 0.4639 |
| [0c8ee03f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51927067899) | 689.855 | 1774.08 | 323.89 | 0.3340 |
| [2df36e12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51927549495) | 1311.148 | 1405.48 | 366.33 | 0.1027 |
| [08b6c609](https://github.com/Layr-Labs/tpow.fast/actions/runs/51927968302) | 1305.456 | 1412.64 | 366.94 | 0.3057 |
| [31667894](https://github.com/Layr-Labs/tpow.fast/actions/runs/51928366138) | 1311.051 | 1413.04 | 366.28 | 0.2856 |
| [dd7b1e2f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51928954558) | 1312.948 | 1414.05 | 365.84 | 0.4415 |
| [a4c7a6e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51929366878) | 1309.928 | 1411.22 | 367.04 | 0.5951 |
| [929c0a6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51929775570) | 1312.606 | 1415.27 | 365.39 | 0.1720 |
| [af0a4577](https://github.com/Layr-Labs/tpow.fast/actions/runs/51930388781) | 1309.770 | 1406.15 | 366.38 | 0.7983 |
| [7cbb8aff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51930998245) | 1312.863 | 1416.28 | 364.97 | 0.5709 |
| [fbf92657](https://github.com/Layr-Labs/tpow.fast/actions/runs/51931400263) | 1315.467 | 1410.41 | 365.35 | 0.3706 |
| [78fcccb6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51932228134) | 1313.220 | 1412.23 | 366.05 | 0.1925 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [7b8d9311](https://github.com/Layr-Labs/tpow.fast/actions/runs/51588222260) | 1311.289 | 1412.03 | 366.08 | 0.2565 |

## Checks

I checked all 4096 logical
channel positions, the packed
weight addresses, 98304 selector
cases and 49152 assignment
candidates against a separate
exhaustive search. I compared
the ordinary, packed and
reordered integer products on a
full synthetic matrix with
16777216 terms. Omitting the
weight change in a negative test
broke all 4096 outputs. I also
tested identity after a
nontrivial order with no cost
data. Optimized and sanitized
host replays agreed.

Four saved synthetic layouts
from two seeds let me reject a
coarser choice shared across
sixteen words. It left every
first layer group unchanged. The
four-word version changed 1, 14,
9 and 16 of 256 groups. The
largest estimated reduction in
this part of the column cost was
0.18 percent. These are
approximate layout models and
the estimate does not translate
directly into throughput.

Both CUDA 13 expansions changed
in thirteen regions. All 68 CUDA
12 bodies matched PR 2157 and
the staged build. CUDA 13
retained 62 of 69 original
bodies and added two
preprocessing kernels. The main
opening kernel gained 24 static
instructions and went from 166
to 168 registers. It still has
230 byte permutations, 128
integer matrix instructions, 54
tensor loads and 148
synchronization instructions.
The other six changed bodies
retained their instruction
counts. I found no spills or
local traffic in the CUDA 13
build. The extra 16 MiB holds
the layer two weight copy for
both paired and side transfers.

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
