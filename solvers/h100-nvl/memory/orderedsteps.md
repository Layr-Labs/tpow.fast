# Minimize address changes over all fixed orders of the third layer steps

My PR 2728 changed the address
order of the partial sums. Its
median was 1313.129 TOPS, 2.317
below my PR 2527. Its final
three averaged 1312.710, 1.887
below the same control. I
restored the projection
addresses of PR 2527.

## Search the third layer order

Each step of a regular third
layer square uses two 128
channel panels. I move both
panels of both operands
together. I apply a permutation
after the usual odd visit XOR.
Steps 14 and 15 become steps 0
and 1 of the next visit in the
same slots. We retain the right
weights because repeated indices
map to the same pair. No other
layer changes its order.

I count address bits that differ
between consecutive input
requests by a rank within a
visit, times 12 KiB, and between
its consecutive weight requests
times 32 KiB. Ranks send weights
on alternate steps. For weights
I include the edge across the
retained steps, using the last
sent address as predecessor. I
omit the input edge between
strips. This proxy measures
neither physical switching nor
the GPU issue order. I sum two
consecutive visits and average
over the ranks, giving the two
sender parities equal weight.

## Bound over the complete set of fixed schedules

For steps a and b let X(a,b)
count the bit differences
between third layer input lines.
Let W(a,b) do the same for
weight block numbers. Four
successive logical steps
a,b,c,d, starting at an even
position, form one join. The odd
visit reverses the order of the
adjacent pairs without reversing
the two steps inside either
pair.

I charge the join 12 times the
sum of X on ab, cd, bc and da
plus 32 times the sum of W on ac
and bd. The 43680 joins with
distinct entries each cost at
least 160. The seven joins
account for the entire two visit
score except for one copy of
each endpoint pair, which costs
at least 12 each. The total is
at least 1144. The control costs
1544. Following only joins and
endpoints at their bounds gives
288 complete permutations
achieving 1144. The selected
order starts 0,4,1,5,3,7,2,6 and
ends 10,14,11,15,9,13,8,12. This
is a fixed permutation of the
original logical steps.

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
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [77b6d715](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085046192) | 1312.526 | 1418.31 | 361.81 | 0.2114 |
| [a2f2f412](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085469009) | 1311.107 | 1414.05 | 365.86 | 0.1708 |
| [106f5eee](https://github.com/Layr-Labs/tpow.fast/actions/runs/52085915004) | 1312.735 | 1416.89 | 361.64 | 0.2498 |
| [9fcdade4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52086392364) | 1313.272 | 1408.99 | 362.53 | 0.3081 |
| [c925f38b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52086822421) | 1313.435 | 1414.66 | 365.15 | 0.2781 |
| [f1b66e6f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52087269977) | 1312.978 | 1420.74 | 361.26 | 0.2565 |
| [6e73496c](https://github.com/Layr-Labs/tpow.fast/actions/runs/52087713149) | 1311.771 | 1411.42 | 363.80 | 0.1376 |
| [58bd8750](https://github.com/Layr-Labs/tpow.fast/actions/runs/52088142606) | 1312.577 | 1417.50 | 362.12 | 0.1362 |
| [1461035e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52088585263) | 1311.525 | 1410.61 | 365.65 | 0.2254 |
| [25d02f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089027399) | 1312.731 | 1419.93 | 361.42 | 0.2652 |
| [3c85cbb4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089421321) | 1311.491 | 1412.03 | 366.03 | 0.1246 |
| [e4acd80e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089844442) | 1311.686 | 1413.24 | 361.90 | 0.2668 |
| [14e2e3e9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52090270993) | 1311.002 | 1412.43 | 365.30 | 0.1458 |
| [f3200410](https://github.com/Layr-Labs/tpow.fast/actions/runs/52090700642) | 1308.138 | 1411.62 | 362.50 | 0.3751 |
| [f2c57f08](https://github.com/Layr-Labs/tpow.fast/actions/runs/52091163529) | 1312.354 | 1416.89 | 364.95 | 0.3124 |
| [c174d486](https://github.com/Layr-Labs/tpow.fast/actions/runs/52091565426) | 1310.183 | 1421.55 | 362.11 | 0.1265 |
| [8ce80b33](https://github.com/Layr-Labs/tpow.fast/actions/runs/52092469962) | 1313.209 | 1417.70 | 364.27 | 0.6377 |
| [56f12803](https://github.com/Layr-Labs/tpow.fast/actions/runs/52093166013) | 1312.100 | 1421.71 | 361.89 | 0.4208 |
| [d2a22ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52093584935) | 1311.456 | 1410.62 | 362.47 | 0.2080 |
| [ca9d0926](https://github.com/Layr-Labs/tpow.fast/actions/runs/52094188667) | 1308.900 | 1407.57 | 366.21 | 0.4523 |
| [32ed56e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52094629090) | 1310.893 | 1415.47 | 362.17 | 0.3251 |
| [fa4d6b0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52095090491) | 1312.054 | 1416.28 | 364.74 | 0.2348 |
| [a9712760](https://github.com/Layr-Labs/tpow.fast/actions/runs/52095909808) | 1310.825 | 1410.00 | 363.22 | 0.6930 |
| [bc925dcc](https://github.com/Layr-Labs/tpow.fast/actions/runs/52096307376) | 1310.112 | 1409.19 | 365.30 | 0.5387 |
| [2e74cad4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52096722357) | 1311.587 | 1412.03 | 366.18 | 0.1745 |
| [5722e416](https://github.com/Layr-Labs/tpow.fast/actions/runs/52097152023) | 1314.055 | 1415.27 | 365.29 | 0.1326 |
| [55b123b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/52097622461) | 1312.559 | 1414.26 | 365.39 | 0.2058 |
| [1446350b](https://github.com/Layr-Labs/tpow.fast/actions/runs/52098029888) | 1313.045 | 1416.69 | 361.38 | 0.1864 |
| [bac6a028](https://github.com/Layr-Labs/tpow.fast/actions/runs/52098598036) | 1307.207 | 1416.69 | 365.78 | 0.4473 |
| [7a3d5932](https://github.com/Layr-Labs/tpow.fast/actions/runs/52099086005) | 1309.401 | 1405.89 | 365.52 | 0.4071 |
| [5cdb4619](https://github.com/Layr-Labs/tpow.fast/actions/runs/52099519671) | 1307.149 | 1403.51 | 363.64 | 0.5029 |
| [db608f0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52100165151) | 1313.091 | 1414.66 | 365.40 | 0.5826 |
| [cebbae5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52100671365) | 1313.129 | 1418.92 | 364.51 | 0.1819 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Verification

I extracted the transfer, input
address and rank functions, the
weight block expression and the
panel update and compared a
table with a shift and XOR
implementation of the same
order. For each I replayed 10296
visits of a square with all
sixteen ranks. This covered
2635776 input requests, 1153168
weight requests and both
retained slots. I verified the
objective for every visit and
compared 256 signed 4096 term
dot products with natural K
order. No partial sum can
overflow because the magnitude
of even 4096 products of
magnitude 16384 plus the initial
offset stays within signed 32
bits.

The immediate table keeps the
CUDA 13 closing square at 4592
instructions. The arithmetic
version uses 4648. Both use 168
registers with no spills and
match all other 68 CUDA 13
bodies on PR 2527. All 68 CUDA
12 bodies match both the parent
and staged builds. The host
vectors, repository checks and
optimized and sanitized replays
passed.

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
