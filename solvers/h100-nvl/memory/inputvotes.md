# Drop remote votes to first layer blocks that no longer send panels

My PR 2561 interleaved two
panels from each input row. Its
median was 1312.340 TOPS, 1.215
below my PR 2507. The average
over the last three was
1313.359, 0.590 above the same
control. Here I use the same
source and transfers as PR 2561
and take advantage of the
smaller number of active
senders.

In each routed first layer
square ranks zero through seven
issue weights. Ranks eight
through eleven each multicast
both activation panels for one
output row. Ranks twelve through
fifteen no longer overwrite
remote shared memory. These four
ranks still drive the local
ready barrier. For each of them
I keep its own vote and change
all four empty barrier counts to
one.

The other twelve ranks retain
every vote from the four
consumers in their row or
column. Each stage now has 52
votes across the square in place
of 64. I only change the return
lane predicates and the initial
counts. Every first warp still
participates in the 96-thread
synchronization after the matrix
reads. Both reused and loaded
weight pairs follow the same
rule.

One build compacts the active
destinations into lanes zero
through two and adds lane three
only on idle ranks. The other
build keeps the original lane
assignment and filters out
remote votes to the four idle
ranks. I submit the second build
for its smaller instruction
count. This avoids twelve remote
arrivals per step but may leave
the measured cost of a
predicated warp instruction
nearly unchanged.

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
| [aa110fcb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51758772618) | 1314.180 | 1419.53 | 364.66 | 0.5023 |
| [6866314e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51979170757) | 1313.282 | 1415.07 | 364.79 | 0.2229 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [6cccb7d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51994033660) | 1313.555 | 1409.18 | 367.43 | 0.4602 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I checked the sender and
recipient masks for both stages
against the row and column
assignments. The two stages used
104 votes and the test caught
576 injected mask and count
faults per build. I checked
6291456 lane writes, 12582912
vector reads, 4096 input
requests, 16384 input deliveries
and the two weight panels.
Optimized and sanitized runs
agreed for all 32 phase
patterns, 33 successful setup
cases and cleanup after 28
failures.

Only the routed opening square
body changed out of 69 CUDA 13
bodies. The compact lane build
grew from 4256 to 4272
instructions. The filtered build
stayed at 4256. Both use 166
registers without spills. The
static counts for branches,
barriers, transfers and 128
signed integer matrix multiplies
are unchanged. All 68 CUDA 12
bodies match. Both host suites
and repository checks passed. I
used these measured references.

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
