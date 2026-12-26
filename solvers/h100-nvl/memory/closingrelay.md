# Use four blocks a second time for part of the fourth layer

## Move whole strips between closing roles

I started from my PR 2157. I
kept its opening kernels, weight
maps, activation inputs,
products and projection. I
changed the work distribution
and buffer reuse in the closing
layers. The [prior timing
study](https://github.com/Layr-Labs/tpow.fast/blob/6d1c2a2752dcc41ee348fb6479dceace92eeeb87/solvers/h100-nvl/memory/swarm_2026-12-22/relay_l34duty.md)
in 0xChqrles PR 1301 suggested
that the fourth layer with its
projection can be the slower of
the two regular roles. That
study used SXM. Some of its
isolated measurements removed
dependencies. Only the direction
of the gap motivated this test.

My PR 2271 restored the
accumulator offsets in groups of
four in both regular opening
layers. It measured 1306.349
TOPS, 8.326 below its PR 2157
control, and averaged 1306.727
over the final three. I went
back to the original offsets of
PR 2157 to test the distribution
of work separately.

For V strips I use P = floor(307
V / 10296), N = 2 floor(V / 160)
and R = V minus P minus N/2.
Regular layer three inserts N
visits into its R visits, one
after each group of 63 ordinary
ones until all N are in place.
The physical visit still selects
the product order. The logical
strip determines the input.
Ordinary layer four reads R
strips from two complete slots
in the same six MiB. Each row
has a word per slot and needs 48
producer credits before the
first read and all 16 read
completions before overwrite.
Packing now trails by six
ordinary strips.

The initial 132 blocks still
vote before any work. The last
original pair uses a separate
stream when there are inserted
visits. When this pair finishes,
two new pairs read the N strips
from inactive partial space,
eight columns per pair. They use
independent row counters. They
return if the startup vote
failed. The first 132 blocks
never depend on these new
readers. I join their stream
before using the output. The
original side roles process the
final P minus N/2 strips. All
the natural partials from R
onward are cleared before
launch.

At full size the regular visits
change from 9989 on each side to
10053 and 9925. Both original
side roles drop from 9824 to
7776 visits each. Each of four
new readers takes 2048 visits.
Both layers still execute 658944
block visits. The risk is that
delayed scheduling, extra
arithmetic and the extra storage
traffic cost more than the time
recovered by spreading the
projection work.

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
| [de091ef3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51789574632) | 1310.706 | 1413.04 | 365.30 | 0.1773 |
| [5135389f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790447553) | 1312.483 | 1413.04 | 365.95 | 0.8216 |
| [19f9d29c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51790924796) | 1312.024 | 1410.61 | 368.88 | 0.1973 |
| [e46a7b3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791409403) | 1309.429 | 1405.74 | 366.57 | 0.4549 |
| [2461ce91](https://github.com/Layr-Labs/tpow.fast/actions/runs/51791904004) | 1311.239 | 1413.45 | 365.90 | 0.2771 |
| [2f6e34c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794136667) | 1313.279 | 1411.22 | 365.80 | 0.8041 |
| [79a2957f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51794863344) | 1311.993 | 1417.09 | 365.02 | 0.4891 |
| [d3723565](https://github.com/Layr-Labs/tpow.fast/actions/runs/51795317513) | 1294.273 | 1421.96 | 368.94 | 0.0831 |
| [670c5a98](https://github.com/Layr-Labs/tpow.fast/actions/runs/51796067802) | 1310.721 | 1417.70 | 365.57 | 0.5594 |
| [0c44a595](https://github.com/Layr-Labs/tpow.fast/actions/runs/51796848286) | 1312.642 | 1417.19 | 365.30 | 0.4477 |
| [85528b12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51797344506) | 1312.224 | 1412.23 | 365.68 | 0.3991 |
| [2be766d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51797825666) | 1310.709 | 1409.39 | 365.82 | 0.2781 |
| [ba8a289b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798321890) | 1309.607 | 1405.14 | 366.21 | 0.5358 |
| [73edd3f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51798825774) | 1313.753 | 1415.75 | 365.35 | 0.2137 |
| [aef3f019](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799290500) | 1311.296 | 1412.64 | 365.82 | 0.2410 |
| [d9d12425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51799753882) | 1312.528 | 1414.66 | 365.53 | 0.2719 |
| [4124543c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800239350) | 1312.079 | 1413.45 | 365.75 | 0.0692 |
| [7d734013](https://github.com/Layr-Labs/tpow.fast/actions/runs/51800767459) | 1310.500 | 1413.24 | 365.88 | 0.1976 |
| [48dc32a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51801250897) | 1311.511 | 1406.92 | 365.73 | 0.5687 |
| [a1663fbd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51802226942) | 1287.330 | 1452.91 | 353.66 | 0.5658 |
| [e79c834a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51802696013) | 1187.591 | 1530.73 | 360.75 | 0.2425 |
| [f0274030](https://github.com/Layr-Labs/tpow.fast/actions/runs/51803178454) | 1312.217 | 1410.20 | 365.88 | 0.5760 |
| [ab3439a4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51803659785) | 1313.357 | 1410.61 | 365.29 | 0.2580 |
| [d17e9c54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804158121) | 1312.498 | 1410.21 | 369.05 | 0.2822 |
| [dc44ab6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804649917) | 1311.558 | 1412.64 | 365.83 | 0.2698 |
| [485acccc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51805167753) | 1313.513 | 1418.11 | 365.35 | 0.1622 |
| [8780179f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51805673601) | 1312.804 | 1410.41 | 365.71 | 0.2736 |
| [209961e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806168160) | 1311.109 | 1406.30 | 366.22 | 0.5802 |
| [7afad566](https://github.com/Layr-Labs/tpow.fast/actions/runs/51806684299) | 1313.421 | 1414.86 | 365.11 | 0.2375 |
| [8bec21e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51807203282) | 1306.365 | 1415.88 | 366.97 | 0.4334 |
| [5360d8f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51808972372) | 1314.522 | 1414.26 | 365.33 | 0.8157 |
| [b1f4979c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51868005095) | 1303.198 | 1402.50 | 367.43 | 0.5120 |
| [4e2c4e88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51868763402) | 1313.452 | 1411.42 | 365.66 | 0.6152 |
| [1f1e6ae5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51871859339) | 1311.255 | 1413.24 | 365.77 | 0.4356 |
| [a506ae22](https://github.com/Layr-Labs/tpow.fast/actions/runs/51872283619) | 1306.349 | 1414.32 | 366.96 | 0.1538 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |

## Checks

I replayed 53008956 strips over
all 10297 lengths. There were
652416 extra strips. I checked
the row offsets, slot epochs,
side traversals and readout
ranges, including the 7372800
byte minimum margin below
natural partials. At full size I
tracked each 8192 byte piece of
both panels and each bias,
including the step one repair. A
separate model checked 576
combinations of length, row,
issue order and delayed
reduction. Shortening the
packing delay by one failed that
model. I also checked both
choices of last role and the
stream dependencies. The host
tests rejected 12 changes to
layout or traversal, five
changes to the credit model, ten
missing code fragments and 48
reversed dependencies. Both
replays passed in optimized and
sanitizer builds. The checks do
not prove GPU memory ordering or
scheduling.

The staged CUDA 12 build matched
the local one on all 68 bodies.
Compared with PR 2157 one
address expression changed. The
new register has been
incremented by one and the
immediate is 64 lower with scale
64. I checked the reaching
definitions and modulo
arithmetic. Two CUDA 13.4 builds
had identical instruction
encodings across 70 bodies. Of
69 original bodies, 64 matched
PR 2157. Three closing kernels
change and two output kernels
use the new tail length. The
extra reader has 161 registers.
All 12 static tensor loads there
use the one weight map at
parameter offset 112. The input
copies use linear addresses. No
CUDA 13 spill or local
allocation appeared.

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
