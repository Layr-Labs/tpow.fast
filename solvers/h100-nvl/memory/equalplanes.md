# Read each opening weight panel across sixteen selected pages

My PR 2483 placed the regular
third intermediate on the reader
side with a pitch of 120 KiB. It
measured 1310.812 TOPS, 3.863
below its PR 2157 control, and
averaged 1309.925 over the final
three. I restored the layout of
all activations from PR 2157.

In my PR 2475 I tested a
three-dimensional request for
the entire opening weight panel.
It required 128 MiB of space and
a lookup of the origin of each
column. Here I use one
two-dimensional transfer of the
same size, with a much larger
stride but a dense 32 MiB
working set. The raw weights are
still available for the side
path.

I reserve 31 temporary pages of
two MiB and use the existing
activation probe on them. At
least sixteen pages must have
the same measured phase. I map
sixteen such pages into a
contiguous range in virtual
memory and release the probe
mapping and the extra pages. If
this setup fails the pipeline
stays off. Each layer has a 2
KiB strip for a given column and
panel on each page. Adjacent
panels share a 4 KiB block. The
choice of block keeps the first
layer on one side and the second
on the other in the address
model. I use the same coordinate
formula in the packer and in the
main and middle load sites.

Each transfer takes sixteen rows
with 256 eight-byte words per
row. The row pitch is two MiB.
The shared memory destination,
row order within the tile and
arithmetic remain those of PR
2157. The side groups still take
paired direct reads from the
original layer weights. I kept
the original closing kernels.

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
| [4ce07195](https://github.com/Layr-Labs/tpow.fast/actions/runs/51959475944) | 1310.167 | 1404.86 | 367.03 | 0.7732 |
| [555bc228](https://github.com/Layr-Labs/tpow.fast/actions/runs/51960109766) | 1310.229 | 1410.41 | 366.40 | 0.7887 |
| [68dd5cae](https://github.com/Layr-Labs/tpow.fast/actions/runs/51960580668) | 1313.592 | 1414.26 | 365.20 | 0.1572 |
| [49f56bde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51961037092) | 1310.804 | 1405.74 | 366.72 | 0.4810 |
| [27612207](https://github.com/Layr-Labs/tpow.fast/actions/runs/51961709647) | 1310.627 | 1402.70 | 366.27 | 0.8005 |
| [d736eb51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51962155779) | 1280.535 | 1452.19 | 352.88 | 0.4149 |
| [3b9c2175](https://github.com/Layr-Labs/tpow.fast/actions/runs/51962583326) | 1310.027 | 1412.03 | 366.33 | 0.4559 |
| [5731f1fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51963024788) | 1311.148 | 1415.07 | 366.38 | 0.4392 |
| [28e1e836](https://github.com/Layr-Labs/tpow.fast/actions/runs/51963488006) | 1312.112 | 1413.85 | 364.87 | 0.2155 |
| [be27c5c7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51964196190) | 1311.523 | 1410.61 | 365.94 | 0.6957 |
| [85e2366f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51964646257) | 1312.891 | 1416.28 | 365.61 | 0.1898 |
| [5f1775dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51965127369) | 1311.731 | 1415.27 | 365.34 | 0.1790 |
| [51fd8093](https://github.com/Layr-Labs/tpow.fast/actions/runs/51965599221) | 1310.158 | 1411.01 | 366.37 | 0.4197 |
| [3432ef97](https://github.com/Layr-Labs/tpow.fast/actions/runs/51966080893) | 1313.530 | 1414.46 | 365.43 | 0.1917 |
| [a91b25a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51966542335) | 1313.211 | 1414.26 | 365.39 | 0.2628 |
| [47d84783](https://github.com/Layr-Labs/tpow.fast/actions/runs/51967307379) | 1313.608 | 1419.32 | 365.64 | 0.4653 |
| [6a472d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51967776195) | 1313.166 | 1414.05 | 365.23 | 0.2537 |
| [6275334b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51968524366) | 1313.168 | 1416.49 | 366.00 | 0.5918 |
| [9d7747d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51969218868) | 1311.336 | 1406.30 | 366.05 | 0.6684 |
| [8586d785](https://github.com/Layr-Labs/tpow.fast/actions/runs/51969687039) | 1309.695 | 1402.30 | 366.53 | 0.4555 |
| [aad03c28](https://github.com/Layr-Labs/tpow.fast/actions/runs/51970138044) | 1312.041 | 1413.65 | 365.06 | 0.2641 |
| [19e8fa88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51970605672) | 1311.182 | 1410.00 | 366.17 | 0.1382 |
| [df515e4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51971074290) | 1308.287 | 1405.14 | 366.87 | 0.5471 |
| [dcca69e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51971525821) | 1312.638 | 1408.18 | 367.07 | 0.2759 |
| [a265bf9a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51971971905) | 1313.208 | 1415.07 | 365.15 | 0.2631 |
| [229dbd40](https://github.com/Layr-Labs/tpow.fast/actions/runs/51972701283) | 1313.708 | 1411.44 | 365.91 | 0.4044 |
| [47a1ad28](https://github.com/Layr-Labs/tpow.fast/actions/runs/51973174375) | 1311.075 | 1411.62 | 366.58 | 0.5279 |
| [944cbff9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51974067472) | 1314.073 | 1417.09 | 365.50 | 0.3956 |
| [09c6eedb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51974783285) | 1312.420 | 1416.08 | 365.63 | 0.4561 |
| [acbb9df0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51975533499) | 1312.335 | 1415.75 | 365.63 | 0.7762 |
| [ab2b512a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51976017278) | 1312.028 | 1413.65 | 366.53 | 0.2124 |
| [bf38d6a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51976793308) | 1310.812 | 1412.64 | 366.94 | 0.7227 |
| [03791e88](https://github.com/Layr-Labs/tpow.fast/actions/runs/51977261339) | 1312.607 | 1417.91 | 365.95 | 0.1564 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I extracted the CUDA 13 packing
coordinates and two-dimensional
tile coordinates. At each of six
phase patterns the CPU replay
verified all 2097152 vector
addresses in both directions. It
checked the selected page
indices for 132064 patterns. I
separately simulated seven
successful initializations and
93 failing paths, including
cleanup. Optimized and sanitized
traces agree. This checks
addressing and simulated
resource handling. It cannot
verify the measured phase or
whether this mapping is faster
on the device.

The CUDA 13 opening square uses
4176 instructions instead of
4296, at the same 166 registers.
The middle group uses 1784
instead of 1816 at 163
registers. Their static weight
requests drop from 36 to 18 and
from 14 to seven. The
replacement packer uses 18
registers. The other 66 kernel
bodies match the control and I
found no spills. All 68 CUDA 12
bodies match both the control
and the staging builds,
including the inherited stack
frame. Both host suites and the
repository checks passed. I used
these measured references.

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
