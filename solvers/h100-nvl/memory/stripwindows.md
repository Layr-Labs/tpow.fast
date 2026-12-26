# Keep two consecutive strips of a panel pair in one 128 KiB region

My PR 2498 used a one MiB pitch
for both the input and opening
weights. It measured 1312.066
TOPS, 3.373 below my PR 2489
control. The average over the
last three was 1313.043, 1.904
below the same control. Here I
return to PR 2489 and change the
storage between layers two and
three.

In my PR 2465 the four row
groups of a panel pair occupied
the same 64 KiB window. The
corresponding data of the next
strip still sat one MiB away.
The median was 1313.530 and the
last three trials averaged
1314.126. I wanted to test
whether the memory accesses from
two consecutive strips benefit
from being closer.

I keep the row bits at 13 and 15
and the panel half at bit 14.
For CUDA 13 I now select the
strip in a pair with address bit
16. The four bits that select a
panel pair move to positions 17
through 20. The home mask does
not include bit 16 or bit 20.
This allows the writer to keep
using its precomputed line
offset with the same correction
for the measured page phase as
in PR 2489. The layer three
readers use the same positions
and the original strides between
pages.

In a given two MiB page the
sixteen sectors for a fixed pair
of panels and two consecutive
strips now occupy the same 128
KiB region. Each strip uses half
the sectors in one 64 KiB window
with parity chosen for its
reader. I kept the original
strip order, page selection,
transfer counts, layouts of the
other activations and all
arithmetic.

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
| [aa110fcb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51758772618) | 1314.180 | 1419.53 | 364.66 | 0.5023 |
| [30aea355](https://github.com/Layr-Labs/tpow.fast/actions/runs/51924745422) | 1314.200 | 1419.53 | 364.89 | 0.2470 |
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
| [b8ae46b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51978004431) | 1311.279 | 1406.10 | 366.67 | 0.6906 |
| [772d423f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51978713652) | 1312.782 | 1416.08 | 365.41 | 0.5551 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

I replayed both complementary
selector patterns over 10296
strips. I checked 2635776
panels, 15814656 sector
locations and 10543104 requests
across three shapes. I verified
that both strips of a pair
occupy disjoint sectors and
reconstructed 3975168 vector
stores and their reads at 1294
selected points. The tests
detected fourteen injected
faults. The optimized and
sanitized runs agreed. I also
compiled and replayed a separate
layout with a 256 KiB
separation.

I checked the producer and
consumer changes in the CUDA 13
expansions. The main opening
body stays at 4240 instructions
and the closing square grows
from 4592 to 4624. None of the
six changed bodies uses more
registers. Their matrix,
transfer, synchronization and
branch counts match the control.
The other 63 bodies are
identical. I found no spills.
All 68 CUDA 12 bodies match both
the control and the staging
builds. Both host suites and the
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
