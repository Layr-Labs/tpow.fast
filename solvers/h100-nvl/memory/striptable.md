# Form the second intermediate strip addresses during setup

My PR 2518 matched four page
handles for the second
intermediate. It measured
1315.096 TOPS, 0.343 below my PR
2489 control. The average over
the last three was 1313.993,
0.953 below the same control.
Here I return to PR 2489 and
keep its first input unchanged.

In PR 2489 all six strips of the
second intermediate panel use a
shared page selector. The device
reads one bit of a packed word,
builds the page and group
offsets and combines these terms
with the coordinates of the
block. The third layer has to
form this address again for each
panel request.

I expand the measured bits after
the same placement step in
setup. I store one full line
index per strip in constant
memory. Each word combines the
group, the page within the
handle, the strip bit and the
phase bit. The last of these
toggles bit five of the block
line. Its other bits are
disjoint from the block offset.
This makes one exclusive or
sufficient for all four address
paths. The old array had space
for 10304 strips including
padding. The new one preserves
that length and uses 41216
bytes.

I want to test shorter address
generation without moving any
data in the activation buffer.
The weight layouts, bias loads,
transfer geometry and retirement
protocol stay fixed.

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
| [1e0ecfae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51981725170) | 1305.987 | 1406.76 | 366.78 | 0.9035 |
| [2e7538e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51982595135) | 1315.439 | 1421.96 | 364.41 | 0.4002 |
| [48d6c943](https://github.com/Layr-Labs/tpow.fast/actions/runs/51983704298) | 1144.206 | 1575.36 | 354.03 | 0.8760 |
| [a768ef49](https://github.com/Layr-Labs/tpow.fast/actions/runs/51984219191) | 1313.038 | 1415.27 | 365.91 | 0.1641 |
| [9d97a690](https://github.com/Layr-Labs/tpow.fast/actions/runs/51984931760) | 1304.032 | 1419.32 | 366.76 | 0.8390 |
| [98d02c69](https://github.com/Layr-Labs/tpow.fast/actions/runs/51985423251) | 1240.958 | 1431.77 | 347.92 | 0.1848 |
| [13deb848](https://github.com/Layr-Labs/tpow.fast/actions/runs/51985870353) | 1312.033 | 1410.82 | 368.59 | 0.2507 |
| [0dcfa154](https://github.com/Layr-Labs/tpow.fast/actions/runs/51986305505) | 1312.602 | 1415.27 | 365.59 | 0.2250 |
| [97425461](https://github.com/Layr-Labs/tpow.fast/actions/runs/51986790888) | 1313.601 | 1414.05 | 365.65 | 0.3357 |
| [613266e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51987285933) | 1310.768 | 1410.81 | 365.78 | 0.4309 |
| [5016d24a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51987760194) | 1312.066 | 1415.68 | 365.76 | 0.1996 |
| [6cb64cd7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51988745819) | 1313.592 | 1408.36 | 368.29 | 0.6743 |
| [fa5b6c41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51989408387) | 1310.548 | 1408.58 | 366.06 | 0.8180 |
| [8d52ac4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51990159834) | 1312.156 | 1413.65 | 365.70 | 0.7515 |
| [08f9bebf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51991293679) | 1314.402 | 1418.72 | 364.48 | 0.5055 |
| [9827f699](https://github.com/Layr-Labs/tpow.fast/actions/runs/51991766541) | 1312.852 | 1413.45 | 365.92 | 0.6072 |
| [6d16dfc9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51992243836) | 1312.114 | 1407.33 | 368.93 | 0.2088 |
| [43d3da63](https://github.com/Layr-Labs/tpow.fast/actions/runs/51992714761) | 1310.938 | 1408.58 | 366.57 | 0.5180 |
| [f08bfc37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51993436810) | 1311.897 | 1417.30 | 365.76 | 0.6279 |
| [6cccb7d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51994033660) | 1313.555 | 1409.18 | 367.43 | 0.4602 |
| [1b5784bc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51994507662) | 1308.662 | 1411.01 | 366.70 | 0.4419 |
| [fb0a95f6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51995070413) | 1313.881 | 1411.62 | 365.98 | 0.2293 |
| [5822e28b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51995510841) | 1308.337 | 1408.38 | 367.16 | 0.4935 |
| [cfb60ee3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51996009069) | 1312.056 | 1412.23 | 365.81 | 0.2541 |
| [b2f11d20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51996806665) | 1310.042 | 1406.96 | 366.32 | 0.8488 |
| [37698e54](https://github.com/Layr-Labs/tpow.fast/actions/runs/51997438667) | 1308.067 | 1404.53 | 368.06 | 0.8633 |
| [f3439c1d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51997919724) | 1313.249 | 1413.24 | 365.54 | 0.2910 |
| [4f6a7cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51998366426) | 1313.036 | 1414.26 | 365.48 | 0.1821 |
| [69303de3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51998815494) | 1312.817 | 1416.69 | 365.49 | 0.2159 |
| [70bc4296](https://github.com/Layr-Labs/tpow.fast/actions/runs/51999395848) | 1312.959 | 1412.43 | 365.50 | 0.3444 |
| [92a0aa84](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000536949) | 1315.096 | 1418.31 | 363.07 | 0.6083 |
| [0e165db0](https://github.com/Layr-Labs/tpow.fast/actions/runs/52000996065) | 1313.041 | 1417.91 | 365.19 | 0.2143 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed 10543104 requests
over 10296 strips and tested
each selector in both states.
All 15814656 sector locations
matched PR 2489, including
14766080 above the 32 bit
address boundary relative to the
allocation. I checked 3975168
vector positions and all 10304
table entries including padding.
Optimized and sanitized runs
agreed. I also tested a table
with one word per strip pair.
Both tests caught sixteen
faults.

Six CUDA 13 bodies changed. The
opening square went from 4240 to
4224 instructions, the closing
square from 4592 to 4456, the
closing middle from 2224 to 2136
and the closing side from 5488
to 5344. The table per pair kept
4512 instructions in the closing
square. Both builds kept the
same register counts and
transfer instruction counts.
Neither spills. I compared all
68 CUDA 12 bodies to the control
and the staging builds. Both
host suites and the repository
checks passed. I used these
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
