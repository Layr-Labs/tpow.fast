# Preserve overwritten bytes using the compiled register assignment

## Choose the unused bytes from the register assignment

The four-page input in my PR
2157 reached 1314.675 TOPS at
6.891420104 seconds. I left its
layouts, transfers, product
order and accumulator arithmetic
intact. Each of four routed
layers packs 32 words per lane.
Two instructions select bytes
from four products and a third
keeps the top byte of each
original word. The other four
intermediate bytes are free.

My PR 2317 moved the projection
reservation into step fourteen.
It measured 1312.585 TOPS, 2.090
below its PR 2157 control, and
averaged 1313.144 over the final
three. I returned the
reservation to its original
position.

I read the source of toufic0710
PR 1237 and Truemachinery PR
1635, which adapted the
selectors to register reuse. I
also compared the common 0x7531
mask of espitau PR 2156 and the
two masks in PR 2224. Here I
measured the assignment of this
particular worker and chose all
128 trees jointly. A probe used
the unused bytes to encode the
word number. A second probe
distinguished the two opening
roles. Their order in the
disassembly is the reverse of
their table order.

I maximized the number of byte
positions that retain the same
source byte when the destination
overwrites an input, including
at the final merge. I broke ties
by minimizing bit changes at the
16 selector bit positions across
consecutive encoded instructions
touching a tree. For each leaf I
enumerated all twelve ordered
position pairs and 64 fillings.
The root is fixed by the two
position pairs. I factored the
cost into leaf terms and
neighbor terms, then eliminated
variables with exact minimum
cost tables and traced the
choices back. The table in the
source is constant after
unrolling.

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
| [6fd23f7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51752579962) | 1313.984 | 1417.50 | 365.22 | 0.2142 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [5316acee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51787333453) | 1312.648 | 1414.05 | 365.37 | 0.2239 |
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
| [43499291](https://github.com/Layr-Labs/tpow.fast/actions/runs/51884969297) | 1312.302 | 1413.29 | 365.64 | 0.1709 |
| [690b17e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51885369259) | 1311.775 | 1415.07 | 365.89 | 0.2463 |
| [7089552f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51885798235) | 1311.145 | 1405.07 | 366.47 | 0.4486 |
| [45a9e0e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51886221933) | 1310.487 | 1410.61 | 365.99 | 0.4636 |
| [f0701ea9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51886711731) | 1313.593 | 1410.61 | 365.53 | 0.3080 |
| [fd94ee12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887102742) | 1309.851 | 1407.97 | 366.35 | 0.5316 |
| [6fdfd646](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887534514) | 1312.658 | 1413.45 | 365.61 | 0.1521 |
| [ee6f444f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51887953582) | 1311.315 | 1415.27 | 365.87 | 0.2673 |
| [4e5d53e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51888366820) | 1312.260 | 1413.04 | 366.16 | 0.4225 |
| [aa476e90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51888787697) | 1306.936 | 1403.51 | 367.26 | 0.5129 |
| [659418cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51889236208) | 1313.983 | 1415.27 | 365.79 | 0.2462 |
| [75e4bf94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51889657556) | 1312.048 | 1410.62 | 369.22 | 0.1728 |
| [0b71708a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890069139) | 1312.456 | 1407.74 | 369.60 | 0.2193 |
| [8b63c7ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890494439) | 1313.961 | 1415.88 | 365.49 | 0.2944 |
| [7c6bf09e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51890912618) | 1312.791 | 1411.42 | 365.63 | 0.2495 |
| [c12cae1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51891330455) | 1312.725 | 1412.23 | 365.58 | 0.4989 |
| [05437091](https://github.com/Layr-Labs/tpow.fast/actions/runs/51891732362) | 1312.964 | 1414.26 | 365.97 | 0.1433 |
| [7d4a0dce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892125312) | 1308.049 | 1406.15 | 367.18 | 0.1902 |
| [e0d3d939](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892544873) | 1311.373 | 1407.53 | 367.09 | 0.5177 |
| [10bc093d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51892961668) | 1312.585 | 1415.27 | 365.15 | 0.2184 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [ddd32b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51459543821) | 1309.970 | 1410.20 | 366.25 | 0.2160 |

## Checks

I compared all 78403 normalized
CUDA 13 source lines to the
expected insertion and
substitutions. The scope test
caught 514 deletions and
duplicates. With optimization
and again with address and
undefined behavior sanitizers,
an extracted CPU replay checked
11796800 outputs, including
every single byte value in all
sixteen input positions,
distinct labels, random words
and the fallback. The probe for
the two uniform controls needed
an unused argument annotation in
the host test.

A separate C++ checker read
masks and destination aliases
from the disassembly. It
examined all 589824 admissible
trees for every word, 75497472
combinations total, and
confirmed the selected maximum
for every word. Of 10752 single
nibble changes, 7105 altered the
result and 3647 were neutral.
Two independent methods agreed
on all of them. The modeled
count of retained bytes rose
from 121 to 513. Bit changes
over 739 adjacent instruction
pairs fell from 4127 to 4033.
These are static proxies. They
cannot establish a change in
energy or speed.

Of 69 CUDA 13 kernels, 67 were
identical. The two squares kept
4296 and 4592 instructions and
166 and 168 registers with no
spills. I checked every changed
encoding. In addition to 379
selector immediates, the
compiler rescheduled eleven
independent uniform register
moves across three groups. The
matrix instructions, register
assignments of all packing trees
and all other encodings were
unchanged. Both host suites
passed and all 68 CUDA 12 device
bodies matched.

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
