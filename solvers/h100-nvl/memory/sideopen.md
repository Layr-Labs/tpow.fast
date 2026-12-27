# Use one paired unicast from the opening weight map for each side block

My PR 2577 grouped third layer
bands by page. Its median was
1311.725 TOPS, 2.080 below my PR
2566. Its final three averaged
1312.228, 0.980 below the same
control. Here I return to PR
2566 and keep its existing third
layer maps.

There are four 1 by 2 opening
clusters that use the second
layer weights in columns
fourteen and fifteen. Each
thread block needs both 32 KiB
panels. PR 2566 has both panels
at a single coordinate of its
packed weight map. Its side
issuers still read three linear
segments from the original
allocation. I now issue one
unicast request using the
existing map. The regular
clusters continue to multicast.

The first input panel is at
offset zero. The second is at
24576 bytes. The two weight
panels start at 49152 and 81920
bytes. They are consecutive,
matching a three dimensional box
of 256 eight byte elements by
two rows by sixteen sectors. The
layer selector is one. The low
and high halves of the panel
range select z equal to zero and
sixteen. The old linear fallback
remains available on the
compatibility build.

Across eight blocks and 10296
strips there are 1153168 weight
requests and 164720 resident
pairs. Three linear loads become
one per fresh pair, eliminating
2306336 issued copies at
identical payload. This does not
reduce the bytes delivered. The
existing packing pass stays
intact. A parallel experiment,
PR 2578 by zereraz, added a
second descriptor and two
separate side requests. I
checked its 1313.114 median and
1312.973 final three average
after compiling this single
request version. The separate
copy of the side columns from my
PR 2551 is unnecessary. The
embedding header uses the strip
expression from my PR 2527. It
has the same row values before
and after the edit.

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
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [c39e4a56](https://github.com/Layr-Labs/tpow.fast/actions/runs/52006275921) | 1315.446 | 1417.30 | 362.76 | 0.5025 |
| [2ebe1cb1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52019238281) | 1311.770 | 1411.62 | 365.38 | 0.2922 |
| [a985e87a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52019666813) | 1313.845 | 1416.28 | 361.75 | 0.1562 |
| [16136307](https://github.com/Layr-Labs/tpow.fast/actions/runs/52020283972) | 1312.624 | 1420.74 | 360.53 | 0.4001 |
| [86089ca1](https://github.com/Layr-Labs/tpow.fast/actions/runs/52020707268) | 1311.715 | 1410.41 | 365.77 | 0.2371 |
| [7dd3cfd5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52021142687) | 1311.833 | 1405.68 | 365.75 | 0.5123 |
| [6da72441](https://github.com/Layr-Labs/tpow.fast/actions/runs/52021552615) | 1312.400 | 1414.86 | 362.27 | 0.2353 |
| [b75013b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52022046608) | 1312.351 | 1413.24 | 364.99 | 0.2145 |
| [65ec5c9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/52022480441) | 1311.644 | 1414.05 | 362.83 | 0.2244 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed both input placements
in optimized and address and
undefined behavior sanitized
builds. This submission puts the
two inputs first. A local
comparison keeps the two weights
together between the two inputs.

The checks covered 12582912
vector stores and reads on the
weight layout, 3072 test
transfers, 132478 page choices
and 110 injected setup failures
with cleanup. They also covered
1179648 input writes, 2359296
input reads and forty first
layer votes per step. The
schedule retained 4324380 paired
multicast sends and 617700
resident pairs across the
regular groups. The model
detected thirty six related
faults and four more in side
addressing.

Compared with PR 2566 only the
opening side body changed among
69 CUDA 13 bodies. It uses 168
registers with no spills. It
shrank from 8480 to 8320 static
instructions, losing 21 linear
copies and adding seven three
dimensional loads. I compared
the 68 CUDA 12 bodies before and
after staging, ran both host
vector suites and checked the
repository. These checks cover
addressing, generated
instructions and host behavior.
Device correctness and
throughput still need the ranked
benchmark.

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
