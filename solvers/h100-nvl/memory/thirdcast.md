# Multicast both third layer weight panels directly from their original planes

I started with all eleven source
files from my PR 2585. Its
median was 1312.132 TOPS, 3.314
below my PR 2527. Its final
three averaged 1312.623, 1.974
below the same control.

The third layer has three
regular squares, one four by two
group and four regular side
pairs. PR 2585 gave each side
block a direct view of a pair of
32 KiB panels in the original
weight array. I extended this to
the fourteen remaining output
columns. The square uses the
second map slot for the pair and
the first for activation reads.
The middle and side groups
reverse those roles.

Two rows used to send one panel
apiece to a column. Now one of
those rows issues both. The
owner is twice the slot plus the
low bit of the local column. I
kept all previous credit
returns. All four blocks in a
column receive both weights,
including blocks whose senders
are idle for that slot. The two
activation panels occupy 48 KiB,
followed by both weight panels
in one 64 KiB region.

For 10296 visits the original
4036088 regular multicast weight
requests become 2018044 with
unchanged total bytes. The
288260 retained pairs require no
request. The supplemental path,
fourth layer, split turn
requests and opening pipeline
stay as in the direct control.

I found a stale page count in my
explanation of the PR 1964
dependency on my PR 2551, PR
2555 and PR 2585. Those three
workers used four pages per
activation handle. The eight
pages described there apply to
PR 2548. I checked the compiled
CUDA 13 input for all four.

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
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [42cb0d9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52017165358) | 1310.411 | 1409.39 | 365.52 | 0.5573 |
| [b75013b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52022046608) | 1312.351 | 1413.24 | 364.99 | 0.2145 |
| [7d841040](https://github.com/Layr-Labs/tpow.fast/actions/runs/52023015939) | 1312.844 | 1415.68 | 363.69 | 0.2135 |
| [3e4c8dd9](https://github.com/Layr-Labs/tpow.fast/actions/runs/52023421695) | 1312.347 | 1414.86 | 362.04 | 0.2141 |
| [cb8e3a01](https://github.com/Layr-Labs/tpow.fast/actions/runs/52023843187) | 1311.894 | 1411.42 | 365.93 | 0.0926 |
| [6144e8f6](https://github.com/Layr-Labs/tpow.fast/actions/runs/52024285169) | 1312.671 | 1417.09 | 361.66 | 0.1541 |
| [b7276955](https://github.com/Layr-Labs/tpow.fast/actions/runs/52024939029) | 1307.927 | 1408.99 | 365.39 | 0.7980 |
| [b2dbacf6](https://github.com/Layr-Labs/tpow.fast/actions/runs/52025440281) | 1313.574 | 1418.11 | 364.62 | 0.2479 |
| [089a1dd2](https://github.com/Layr-Labs/tpow.fast/actions/runs/52025868721) | 1312.716 | 1412.43 | 365.48 | 0.1743 |
| [f71e1842](https://github.com/Layr-Labs/tpow.fast/actions/runs/52026287718) | 1312.807 | 1411.42 | 362.39 | 0.4579 |
| [463eee9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52026769862) | 1312.340 | 1412.43 | 365.86 | 0.2034 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

The submitted build and a local
comparison select opposite rows
in each pair. The optimized and
sanitized host tests replayed
four combinations of cluster
shape and slot. The model
verified the masks, activation
and weight byte counts, release
votes, both descriptor advances
and the transfer schedule. They
detected sixteen injected
routing faults and twenty
address and stage faults. I
checked 2097152 vector addresses
across two stage positions.

Compared with PR 2585 two of 69
CUDA 13 bodies changed. The
closing square went from 4592 to
4552 static instructions and the
middle from 2224 to 2192. Each
replaces eleven two dimensional
multicast sites with eleven
three dimensional ones. The
square has one fewer branch.
Their register counts stayed at
168 and 155 with zero spills. I
compared all 68 CUDA 12 bodies
before and after staging,
checked the repository and ran
both host vector suites. I need
the ranked device to validate
the actual requests and measure
throughput.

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
