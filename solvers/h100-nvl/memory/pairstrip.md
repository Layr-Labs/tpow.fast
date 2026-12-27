# Read the second layer output in pairs without changing the stores

My PR 2569 paired the two
opening inputs. Its median was
1310.367 TOPS, 4.035 below my PR
2502. Its final three averaged
1308.889, 4.824 below the same
control. Here I use PR 2502
directly and keep the opening
code intact.

The first bit of the panel
number in PR 2502 already
selects a distance of sixteen
KiB within the third layer
input. That bit is outside the
phase mask. For an even panel I
can read both sectors from the
same strip at that spacing. Each
sector has two rows of 2048
bytes. I repeat this across the
six bands with 32 MiB between
them. The second version divides
each sector into 32 rows of 128
bytes.

All writes of the second layer
are unchanged. Only the routed
third layer squares use the new
tensor map. The middle and side
groups keep the full panel map.
Of eight potential input senders
on a slot I use the four with
the third rank bit clear. One
sender per row reads the
complete pair into shared
memory. The two weight panels
still come from separate blocks
and now sit after the inputs.
All four release votes remain in
place on both slots.

Each square now issues 1812112
transfers including the weights
across 10296 visits, down from
2471056. The consumers still
receive 9884224 panels and
return 10543104 votes. I use the
long rows here. The expected
benefit is lower issue work.
Possible costs are a longer
transfer and the extra
coordinate computation.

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
| [011b5a70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51740190172) | 1314.187 | 1420.34 | 365.27 | 0.2497 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [13a7d815](https://github.com/Layr-Labs/tpow.fast/actions/runs/51775414033) | 1311.616 | 1418.31 | 365.63 | 0.4193 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [08f9bebf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51991293679) | 1314.402 | 1418.72 | 364.48 | 0.5055 |
| [18717cf3](https://github.com/Layr-Labs/tpow.fast/actions/runs/52013886599) | 1313.890 | 1422.57 | 361.50 | 0.6614 |
| [c26046d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/52014373701) | 1312.829 | 1411.64 | 364.90 | 0.2057 |
| [78de832a](https://github.com/Layr-Labs/tpow.fast/actions/runs/52015084946) | 1313.239 | 1412.64 | 361.16 | 0.6677 |
| [cbd75881](https://github.com/Layr-Labs/tpow.fast/actions/runs/52015904483) | 1312.413 | 1413.24 | 361.69 | 0.7105 |
| [c260de26](https://github.com/Layr-Labs/tpow.fast/actions/runs/52016475437) | 1313.084 | 1421.76 | 361.59 | 0.1843 |
| [42cb0d9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/52017165358) | 1310.411 | 1409.39 | 365.52 | 0.5573 |
| [c43ff8e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/52018367896) | 1313.544 | 1416.49 | 362.94 | 0.8397 |
| [5e94719e](https://github.com/Layr-Labs/tpow.fast/actions/runs/52018825573) | 1312.676 | 1414.86 | 364.24 | 0.2631 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed 1317888 request
origins and all 15814656 sector
addresses against the second
layer writes under both phase
choices. I checked 2635776 slot
visits including the reused
weight pairs, 763392 modeled
events, 436224 acquires and
430848 ordering relations.
Optimized and sanitized runs
agreed and caught 23 injected
faults. The model checks
dependencies and addresses. It
cannot establish hardware
progress.

Relative to my PR 2502 both
builds change one of 69 CUDA 13
bodies. The closing square drops
from 4608 instructions to 4592
with long rows or 4576 with
short rows. Both use 168
registers. Eleven static
multicast sites change from
three to four dimensions.
Barrier and branch counts are
unchanged. Both retain 144
signed multiplies of width 256
plus the projection
instructions. Neither spills.
Both match all 68 CUDA 12 bodies
and pass both host suites and
repository checks. I used these
measured references.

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
