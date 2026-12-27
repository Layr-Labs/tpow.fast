# Optimize four linked quartets at once during setup

My PR 2706 paired second layer
inputs to share weights. Its
median was 1311.491 TOPS, 3.955
below my PR 2527. Its final
three averaged 1311.378, 3.219
below the same control. I
returned to all eleven files of
PR 2527 for this independent
experiment.

## Four linked quartets

My starting point already
chooses the orientation of a
quartet among all 24
possibilities. An orientation
can look expensive because a
neighbor is fixed, even when
changing both would be cheaper.
I extended the two quartet
search of akki-rock05 PR 2576 to
four quartets without changing
membership. These form a square
in the switching model. The row
links join zero to two and one
to three. The column links join
zero to one and two to three.
The fourth layer only needs the
row links.

I score every orientation
against its own internal links
and the fixed external
neighbors. Four small matrices
store the price of each pair of
orientations on the internal
edges. I fix the opposite
corners zero and three. For
every one of these 576 choices
the other two quartets have no
edge between them. I can
minimize each over 24
orientations and add both minima
to the costs of the fixed
corners. That takes 27648 inner
choices instead of enumerating
all 331776 tuples. The identity
wins a tie with the incumbent.

Four launches each handle 64
groups per layer. For group g,
the low color bit is bit zero of
g. The high bit is the exclusive
or of bits one and two. Every
external edge crosses colors.
All four launches use the setup
stream. The kernel reads only
the original sixteen channels in
its group and neighbors outside
the active color. It writes one
permutation of those sixteen
values. The timed dense kernels
receive the same shapes and the
same map layout.

I used the original four color
cost including the two row
directions and the column term
with the original endpoints. A
second version also charges
crossed links between the upper
and lower halves of adjacent
steps. These prices estimate
switching. Actual time also
includes the cost of the new
setup work.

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
| [747c45cc](https://github.com/Layr-Labs/tpow.fast/actions/runs/52033532224) | 1312.249 | 1413.24 | 362.33 | 0.4692 |
| [c56b8ce1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52041692936) | 1311.655 | 1414.05 | 363.86 | 0.1664 |
| [53a0eeaf](https://github.com/Layr-Labs/tpow.fast/actions/runs/52067259165) | 1314.515 | 1420.54 | 361.29 | 0.2215 |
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
| [58bd8750](https://github.com/Layr-Labs/tpow.fast/actions/runs/52088142606) | 1312.577 | 1417.50 | 362.12 | 0.1362 |
| [1461035e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52088585263) | 1311.525 | 1410.61 | 365.65 | 0.2254 |
| [25d02f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089027399) | 1312.731 | 1419.93 | 361.42 | 0.2652 |
| [3c85cbb4](https://github.com/Layr-Labs/tpow.fast/actions/runs/52089421321) | 1311.491 | 1412.03 | 366.03 | 0.1246 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Verification

I extracted the new CUDA 13
device code into a host replay.
Coroutines emulate all 256
threads and the reduction and
barrier order. A reference
constructs neighbors by stepping
the eight positions of each
sequence, enumerates all
permutations and checks the full
objective. Each build passed
339738624 joint assignments
across 1024 groups with
synthetic symmetric distances. I
checked the costs of all single
orientations and all pair
tables. The same choices held
with thread and block orders
reversed. The replay verified
256 signed products, 16 tie
cases and 48 injected faults.
This establishes the minimum for
each group with its neighbors
fixed. It makes no claim of a
globally optimal permutation or
a measured energy saving.

The original 69 CUDA 13 and 68
CUDA 12 kernel bodies match my
PR 2527. The additional CUDA 13
setup kernel uses 32 registers
and 14336 bytes of shared
memory. It contains 912 static
instructions in this version and
904 with the crossed links. I
found no spills. Both host
vectors, staged comparisons and
repository checks passed.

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
