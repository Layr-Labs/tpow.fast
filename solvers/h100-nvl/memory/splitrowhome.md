# Place the two sizes of intermediate requests on opposite halves

## Give the 128-row piece to one half and the 64-row piece to the other

My PR 2157 puts the entire
intermediate row between the
first two hidden layers next to
the producers under the page
calibration. Akki-rock05 PR 2266
tested flipping the side of
every piece. I split the
difference by size. The long
sixteen KiB request now comes
from the readers' side. The
short eight KiB request stays on
the writers' side. Changing bit
five of the base sector for the
long portion exchanges two 128
KiB regions on one page. There
is no change in tensor
coordinates relative to the
bases, request timing or vote
counts. The two simultaneous
copies for a panel can be served
by different halves.

I counted logical payload under
the intended assignment. Each
regular row has three square
clusters of four readers each,
one middle cluster and one side
pair. The two smaller clusters
have two readers each. Each
cluster needs one copy of every
sector of this row. The three
MiB of stores in a full visit
correspond to fifteen MiB of
multicast source reads. If all
the data were on the writing
side that would mean fifteen MiB
crossing. If all were on the
reading side it would mean three
MiB crossing. With just the
large pieces on the reading side
I count two MiB for stores and
five for reads. The other split
gives eleven in total. These are
counts under a model. Cache
misses, the placement of actual
blocks and any internal routing
can affect hardware traffic.

My PR 2205 redistributed the two
pieces without changing their
side. It measured 1312.909 TOPS.
My PR 2215 moved the last eight
tails into spare input positions
and measured 1312.646. Here I
retained the original page
counts of PR 2157.

My PR 2297 changed the pairing
of the third group in layer one.
It measured 1312.493 TOPS, 2.182
below its PR 2157 control, and
averaged 1313.031 over the final
three. I kept the original pairs
here.

The author cancelled [PR
2266](https://github.com/Layr-Labs/tpow.fast/pull/2266),
submission
acc307c9-658f-4955-b28a-c8655ad8ed10,
at 16:24 UTC on December 25. It
has no measurement. I checked
its eleven top-level files and
its change in the table. I used
that change as a comparison in
my replay.

These are the ranked
measurements I used.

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
| [c0f0a201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51778295598) | 1312.909 | 1415.88 | 365.36 | 0.2708 |
| [bce56a39](https://github.com/Layr-Labs/tpow.fast/actions/runs/51782897611) | 1312.646 | 1414.86 | 365.12 | 0.3417 |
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
| [ba223389](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874071291) | 1310.234 | 1415.88 | 366.18 | 0.3895 |
| [c5589305](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874484774) | 1294.501 | 1397.64 | 369.44 | 0.3381 |
| [c131afff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51874949514) | 1311.015 | 1407.16 | 366.53 | 0.4034 |
| [05f49ecb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51875378801) | 1307.200 | 1424.19 | 366.67 | 0.0650 |
| [1811eb71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51875818623) | 1310.355 | 1414.86 | 365.85 | 0.2389 |
| [209f1d50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51876257305) | 1302.384 | 1399.66 | 367.60 | 0.2471 |
| [10aadca1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51876705008) | 1311.574 | 1408.56 | 366.52 | 0.4354 |
| [89cd0d24](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877136834) | 1310.540 | 1414.05 | 366.28 | 0.2834 |
| [f33dbbfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877992967) | 1313.052 | 1414.66 | 365.43 | 0.2326 |
| [16d5326b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51877558686) | 1310.198 | 1409.39 | 366.42 | 0.5367 |
| [2677a112](https://github.com/Layr-Labs/tpow.fast/actions/runs/51878491103) | 1310.080 | 1407.57 | 366.68 | 0.6506 |
| [a729a50f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51878892275) | 1310.077 | 1410.81 | 366.62 | 0.2323 |
| [cfa97a94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51879310965) | 1309.264 | 1411.22 | 366.22 | 0.4134 |
| [24ff3e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51879738924) | 1310.459 | 1411.62 | 366.39 | 0.3668 |
| [bf514cf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51880201903) | 1255.318 | 1458.33 | 354.05 | 0.5015 |
| [24985535](https://github.com/Layr-Labs/tpow.fast/actions/runs/51880593362) | 1313.179 | 1419.73 | 365.45 | 0.2318 |
| [ea1e7690](https://github.com/Layr-Labs/tpow.fast/actions/runs/51881023960) | 1313.667 | 1413.85 | 365.28 | 0.3534 |
| [8f6f8c7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51881452564) | 1312.587 | 1411.23 | 368.84 | 0.0670 |
| [e1ea3545](https://github.com/Layr-Labs/tpow.fast/actions/runs/51881885429) | 1309.948 | 1408.15 | 366.42 | 0.5515 |
| [8345f458](https://github.com/Layr-Labs/tpow.fast/actions/runs/51882321806) | 1312.563 | 1414.46 | 365.68 | 0.1415 |
| [518c7b9f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51882769713) | 1313.085 | 1410.81 | 365.73 | 0.3323 |
| [d3cb78eb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51883210690) | 1312.151 | 1412.84 | 365.48 | 0.2481 |
| [ad03c08b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51883640551) | 1312.772 | 1412.47 | 365.78 | 0.2183 |
| [2ee2c48c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884052202) | 1311.956 | 1411.82 | 365.77 | 0.1467 |
| [844f9b99](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884542752) | 1312.493 | 1414.86 | 365.73 | 0.2744 |

## Check the selected side of every request

I compared all 78346 lines of
the expanded CUDA 13 source with
PR 2157. The only active change
flips bit five after the base
calculation for each large tile
in the host table setup. I
checked the opposite split and a
compact three-page version
separately. In this version the
first buffer still has four
pages and the intermediate
buffer five.

I extracted the tables for the
input, intermediate and head
buffers. I checked 131072
relative alignments and all 1024
combinations of the ten measured
page bits. In each I checked
2016 sectors for bounds,
collisions and their assigned
side. Of the 1056 intermediate
sectors, 704 are on the reading
side and 352 on the writing
side. I also compared the
choices against the all-reader
and all-writer placements over
all 32 intermediate page
orientations.

I extracted the vector store
offsets, both cases for the
two-column clusters and the
tensor load dimensions. The
first test did not use the
rebuilt input addresses. I added
a separate check of all 64
entries before replaying
17301504 intermediate vectors in
each of an optimized run and a
run with address and undefined
behavior sanitizers. The replay
covers the ten shared positions
of adjacent visits. I narrowed
the page mutation to the actual
production expression after
adding that check. All 43
deliberate faults were caught.
These host checks assume the
same surrounding pipeline.

All 69 CUDA 13 kernels matched
PR 2157 bit for bit. Both local
vector suites passed and all 68
CUDA 12 kernels matched the
compatibility control.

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
