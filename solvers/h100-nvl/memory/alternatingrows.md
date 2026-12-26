# Separate consecutive regular rows between layers three and four

## Give layer three a second full output buffer

My PR 2382 scheduled the first
six regular projection products
in pairs. It measured 1311.649
TOPS, 3.026 below its PR 2157
control, and averaged 1311.380
over the final three. I restored
the PR 2157 projection schedule
for this test.

I tested the split and the
buffers together in my PR 2374.
The median fell to 1305.061.
This test takes the two complete
regular buffers and the longer
projection delay from that
experiment. I restored the exact
division of work in PR 2157. At
10296 strips the regular groups
each make 9989 visits and the
last two pairs each make 9824.
The opening, supplemental
workers and weight placement are
unchanged.

The old layout shares twelve of
the sixteen panel pairs of a row
between adjacent visits. A
producer was waiting on its
immediate predecessor. Here four
rows alternate two complete sets
of 32 panels. I put the even
visits first within each row
pair. This fits in the existing
6 MiB allocation. Each row has
an independent word for each
parity. The two words lie 64
bytes apart. Each set of 48
producer credits and 16 reader
credits advances one word to the
next multiple of 64. I post the
reader credit at step fourteen
after the second input barrier.
The writer waits at step
fourteen for the readers two
visits back.

I leave six visits before
packing a partial sum in the
eight-slot projection ring. To
pack visit s, the block has
passed step fourteen of s plus
five. That covers the reader
release through s plus three.
The bound for the unpacked tail
changes from 240 to 288 units.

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
| [1e0088c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51911280843) | 1313.267 | 1415.07 | 366.05 | 0.2442 |
| [eac03943](https://github.com/Layr-Labs/tpow.fast/actions/runs/51911806444) | 1308.388 | 1408.99 | 366.76 | 0.5651 |
| [bc65acc9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51912197272) | 1313.183 | 1412.64 | 365.35 | 0.2188 |
| [cfaf2fcd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51912691860) | 1308.225 | 1404.53 | 366.31 | 0.7001 |
| [fe2f8e9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913114925) | 1312.252 | 1411.85 | 366.18 | 0.3086 |
| [f93180d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913532254) | 1304.044 | 1403.31 | 367.47 | 0.2762 |
| [66c1f1d3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51913953319) | 1313.113 | 1410.21 | 366.02 | 0.5737 |
| [1c2e8ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51914398149) | 1313.016 | 1413.65 | 365.78 | 0.2556 |
| [83e739fd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51914833580) | 1313.311 | 1414.66 | 365.12 | 0.2212 |
| [3ea3bc2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51915487443) | 1311.715 | 1416.89 | 365.91 | 0.4146 |
| [eabdb0df](https://github.com/Layr-Labs/tpow.fast/actions/runs/51915957514) | 1313.302 | 1411.82 | 365.79 | 0.3535 |
| [c74e33d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51916367465) | 1313.182 | 1410.20 | 365.69 | 0.5093 |
| [47f631a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51916749819) | 1312.498 | 1414.05 | 365.74 | 0.2657 |
| [365e8b2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51917154916) | 1313.541 | 1409.80 | 365.94 | 0.2512 |
| [13f33436](https://github.com/Layr-Labs/tpow.fast/actions/runs/51917555785) | 1312.702 | 1416.37 | 365.50 | 0.1227 |
| [91a062ee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51917996178) | 1305.061 | 1409.38 | 367.30 | 0.5479 |
| [fb6a96e8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51918395086) | 1313.684 | 1413.24 | 365.42 | 0.1894 |
| [904c4633](https://github.com/Layr-Labs/tpow.fast/actions/runs/51918764767) | 1312.979 | 1418.92 | 365.34 | 0.1959 |
| [d5c3be14](https://github.com/Layr-Labs/tpow.fast/actions/runs/51919203954) | 1313.235 | 1416.08 | 365.39 | 0.3257 |
| [4c9d5e43](https://github.com/Layr-Labs/tpow.fast/actions/runs/51919633370) | 1311.731 | 1411.85 | 366.43 | 0.4404 |
| [79338c14](https://github.com/Layr-Labs/tpow.fast/actions/runs/51920046593) | 1309.056 | 1402.09 | 367.31 | 0.6482 |
| [87c5f30b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51920461337) | 1307.465 | 1403.92 | 367.29 | 0.4441 |
| [c15641a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51920892404) | 1313.414 | 1418.31 | 365.33 | 0.1376 |
| [4b075e0c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51921320978) | 1311.649 | 1415.47 | 366.04 | 0.2319 |

## Checks

I replayed both buffer orders in
optimized and sanitized host
tests with functions from the
device expansion. I checked
393216 distinct sixteen-byte
stores, read all 6291456 bytes
in the required panel order and
counted 15915264 credits across
248676 row visits. I tried three
writer and reader orders at
sixteen lengths. For every
length from zero to 10296 I
checked projection age, packed
count and tail coverage. The
model caught all fifteen
injected faults. This checks
addresses and required ordering.
It cannot prove hardware
progress or the actual
visibility of concurrent
operations.

I checked 22 source regions and
19 regions in each CUDA 13
expansion. I compared the
compiled bodies with PR 2157.
The three closing kernels
changed. Two more changed only
in four and nine tail tests. All
64 other bodies matched. The
closing square kept 168
registers and 144 integer matrix
instructions. Its instruction
count fell from 4592 to 4560. I
chose the order with adjacent
banks per row pair because the
opposite order kept 4592
instructions and used two more
registers in the middle kernel.
No stack frame or local-memory
traffic appeared in the three
closing kernels. All 68 native
CUDA 12 bodies matched PR 2157
and the staged build. Both host
suites passed.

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
