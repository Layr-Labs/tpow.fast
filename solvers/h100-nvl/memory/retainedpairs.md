# Issue projection pairs against the retained weight tile

## Start the paired projection as soon as the retained tile is ready

On PR 2157 I combined retention
of the 8192-byte projection tile
with interleaved packing. The
third warpgroup reads four
16-byte vectors per thread
before the first visit if the
block has any work. The next
four K planes release the high
activation panel when the group
waits down to two commits at
step fifteen. After a join the
128 lanes store their vectors,
fence the asynchronous proxy and
join again. Thread 256 publishes
to the original barrier. The
early high transfer ends before
this region. The late high
transfer needs the original
release.

My PR 2345 issued the projection
in four pairs. It measured
1311.415 TOPS, 3.260 below its
PR 2157 control, and averaged
1310.969 over the final three.
My PR 2356 exceeded the trial
zero warmup limit with an extra
join for wide bias loads and
returned no score. I left out
those changes. Here I combined
the pairs with the retained tile
from my PR 2330.

Each warpgroup packs two
projection planes and waits for
publication before the first
product. After issuing that pair
it packs the next two and
repeats. I use distinct inputs
and one explicit commit across
the eight products. PR 1629 used
two buffers with waits before
reuse. Here no product reuses a
pending input. The packed
reductions stay in the current
visit. I kept one resident bias
pair and the register broadcast
from PR 2255.

I want to overlap the remaining
packing with matrix work.
Starting earlier can also put
publication on the critical
path. The earlier product
position alone cannot tell us
whether the tile is ready.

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
| [d17e9c54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51804158121) | 1312.498 | 1410.21 | 369.05 | 0.2822 |
| [ab8bba68](https://github.com/Layr-Labs/tpow.fast/actions/runs/51894199387) | 1312.680 | 1413.70 | 368.53 | 0.1870 |
| [9a4acc89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51894626111) | 1309.097 | 1403.31 | 366.68 | 0.7364 |
| [d2220575](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895048820) | 1313.448 | 1412.47 | 366.22 | 0.2641 |
| [3e46c73d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895455951) | 1312.978 | 1413.65 | 366.09 | 0.2360 |
| [78f90c2c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51895857108) | 1312.994 | 1413.45 | 365.89 | 0.1982 |
| [2e29fac4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51896278462) | 1312.747 | 1413.04 | 365.82 | 0.1664 |
| [1ddf665d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51896702533) | 1310.092 | 1410.62 | 366.64 | 0.1457 |
| [d621cc60](https://github.com/Layr-Labs/tpow.fast/actions/runs/51897117349) | 1283.829 | 1444.18 | 354.32 | 0.5960 |
| [87698942](https://github.com/Layr-Labs/tpow.fast/actions/runs/51897526347) | 1311.940 | 1414.86 | 365.78 | 0.1904 |
| [0aed999c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51897921813) | 1312.120 | 1415.27 | 365.79 | 0.1886 |
| [d3d52d08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51898390722) | 1310.084 | 1414.11 | 366.30 | 0.5080 |
| [1497beee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51898801198) | 1309.960 | 1415.96 | 366.71 | 0.1874 |
| [c3034c38](https://github.com/Layr-Labs/tpow.fast/actions/runs/51899288685) | 1308.436 | 1401.28 | 368.19 | 0.7516 |
| [ddc7c517](https://github.com/Layr-Labs/tpow.fast/actions/runs/51899698848) | 1303.802 | 1401.28 | 367.13 | 0.1561 |
| [0e41fbed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51900104320) | 1313.224 | 1412.88 | 366.31 | 0.3570 |
| [bee91ec0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51900798983) | 1309.955 | 1405.95 | 366.69 | 0.8839 |
| [29c3c211](https://github.com/Layr-Labs/tpow.fast/actions/runs/51901282440) | 1313.929 | 1421.15 | 365.19 | 0.2652 |
| [a86d4f37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51901698931) | 1313.136 | 1416.08 | 365.66 | 0.2468 |
| [ab08d9ab](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902083766) | 1312.922 | 1412.84 | 366.03 | 0.2814 |
| [41105b4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902536299) | 1311.815 | 1408.58 | 366.22 | 0.5417 |
| [bb0c9ebf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51902960175) | 1312.418 | 1413.45 | 366.09 | 0.2692 |
| [d63a28d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51903399589) | 1313.800 | 1419.53 | 365.28 | 0.2114 |
| [5027bb6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51903791597) | 1313.599 | 1416.08 | 365.38 | 0.1079 |
| [ab9a7fa5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51904774770) | 1311.415 | 1420.34 | 365.74 | 0.3587 |
| [6a50262e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51905185277) | 1310.688 | 1413.45 | 366.10 | 0.1333 |
| [9f3f3b62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51905578209) | 1308.495 | 1416.08 | 366.27 | 0.1796 |
| [2f5a1ae0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51905961935) | 1310.260 | 1411.82 | 365.80 | 0.4314 |
| [8e3ab0f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51906371777) | 1312.473 | 1417.09 | 365.29 | 0.1920 |
| [5c5abce3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51906786769) | 1311.191 | 1414.32 | 366.46 | 0.2079 |
| [69847529](https://github.com/Layr-Labs/tpow.fast/actions/runs/51907200017) | 1309.692 | 1410.00 | 366.21 | 0.2068 |
| [2480386f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51907608782) | 1310.572 | 1411.42 | 366.39 | 0.4271 |
| [4d02d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908016432) | 1313.498 | 1416.28 | 365.42 | 0.2526 |
| [b88a25df](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908412971) | 1311.463 | 1410.00 | 367.28 | 0.5155 |
| [9cecdd3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51908821188) | 1311.091 | 1412.67 | 366.13 | 0.2170 |
| [b07d49f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51910846014) | 1310.620 | 1402.09 | 369.12 | 0.8854 |
| [a5eca9e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51455866460) | 1306.967 | 1416.49 | 366.35 | 0.2243 |

## Checks

I tested the paired issue order
with deferred additions, with
retained weights and with both.
Each compiled without spills at
168 registers. This submission
keeps the retained weights
without deferred additions. I
checked 78415 preprocessed lines
and 87226 with device
instructions enabled. The
comparisons caught 608 and 710
targeted omissions and
repetitions.

I updated the test's extraction
range for the longer packing
function. I matched the retained
weight and descriptor replays to
the earlier version byte for
byte. The replay covered 53280
visits, 27279360 vector stores
and 9437184 projection bytes. I
checked 116224 required orders
and exposed 206 broken cases. I
traced the matrix inputs across
196608 lane visits in optimized
and sanitizer builds. Both
caught all 54 injected errors.

I compared the CUDA 13 code to
the earlier retained weight
build. I checked the sixteen
live weight registers across the
loop, their load and store
positions, the proxy fence and
both joins. I also checked
register reuse across the eight
products. The closing square
kept 4496 static instructions.
The first projection moved 198
slots earlier and the last wait
moved three slots later. The
other 68 device bodies matched.
Both host suites passed and all
68 CUDA 12 bodies matched.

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
