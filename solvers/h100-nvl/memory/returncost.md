# Include weights landing in the same slot in the channel ordering cost

## Order columns using the previous weight in each shared slot

My PR 2465 placed four second
output row groups in the same 64
KiB region on each page. It
measured 1313.530 TOPS, 1.145
below its PR 2157 control, and
averaged 1314.126 over the final
three. I dropped that layout.

I started from all eleven source
files in my PR 2157. Changing
the sign weight in my PR 2422
left a 1312.174 median. I
returned to the original
distance matrices. I also
reviewed the K16 cross-step
links of akki-rock05 PR 2462. I
chose a separate set of
neighbors from the order of the
transfers.

The regular groups alternate two
shared slots. Each step uses two
panels of 128 columns. The next
fresh data that replaces a
weight in the same slot is 512
logical positions away in either
direction. On the reverse sweep
the first two steps reuse the
last pair of slots. Reversing
the fourth layer panel order
also preserves the distance. For
a quartet of four positions the
neighbors are therefore 128
quartets away. I add the
existing column distances along
those edges with coefficient
eight. There is no wrap between
the two ends of the sweep. The
first three output permutations
have column costs from their
successor. The last output keeps
the row objective alone.

I fold bit seven of the quartet
index into the second color bit.
This separates the new neighbors
and keeps the endpoints of every
original edge in separate
colors. I inverted the new
coloring to obtain the quartet
index from the launch
coordinates. The original two
passes still visit all 1024
quartets in each of four layers.
The number of launches is
unchanged. Every update selects
a permutation of the original
four channels. The same
permutation indexes the next
weight and the previous output
and bias. The goal is to reduce
switching in the data delivered
to a shared slot. Actual
switching was not measured.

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
| [8df00135](https://github.com/Layr-Labs/tpow.fast/actions/runs/51941573222) | 1312.174 | 1405.68 | 369.02 | 0.5314 |
| [104abce3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51947376761) | 1310.944 | 1413.65 | 366.12 | 0.2706 |
| [96fb36d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51948144417) | 1312.079 | 1413.65 | 365.59 | 0.7340 |
| [58e77343](https://github.com/Layr-Labs/tpow.fast/actions/runs/51948575575) | 817.186 | 1772.29 | 350.68 | 0.1770 |
| [ebdb91f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51949065707) | 1310.518 | 1405.27 | 366.51 | 0.1754 |
| [a16542bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51949471336) | 1312.604 | 1413.85 | 365.90 | 0.1808 |
| [0efa5038](https://github.com/Layr-Labs/tpow.fast/actions/runs/51950334059) | 1314.086 | 1414.46 | 365.32 | 0.8031 |
| [95d98f81](https://github.com/Layr-Labs/tpow.fast/actions/runs/51952677129) | 1311.259 | 1415.68 | 365.01 | 0.8018 |
| [4364c2b3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51953554537) | 1311.665 | 1410.81 | 365.97 | 0.8290 |
| [c40cddd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51953981659) | 1308.453 | 1403.11 | 367.30 | 0.6028 |
| [17d8d829](https://github.com/Layr-Labs/tpow.fast/actions/runs/51954579143) | 1312.587 | 1408.99 | 367.61 | 0.8219 |
| [ab10d79b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51955034296) | 1309.740 | 1416.78 | 366.02 | 0.1423 |
| [1bdac4da](https://github.com/Layr-Labs/tpow.fast/actions/runs/51955468197) | 1312.623 | 1419.32 | 365.44 | 0.2478 |
| [692fc5d4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51956076110) | 1312.627 | 1409.80 | 366.13 | 0.7289 |
| [87ec526e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51956686960) | 1313.235 | 1415.75 | 366.22 | 0.4983 |
| [bdcc9525](https://github.com/Layr-Labs/tpow.fast/actions/runs/51957304994) | 1313.253 | 1411.23 | 366.13 | 0.5184 |
| [03a1c1a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51957730877) | 1311.754 | 1416.49 | 365.77 | 0.2058 |
| [cf60fe70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51958183247) | 1312.707 | 1414.66 | 365.82 | 0.1017 |
| [0072af46](https://github.com/Layr-Labs/tpow.fast/actions/runs/51958842117) | 1312.514 | 1410.61 | 365.52 | 0.8593 |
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
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Checks

I replayed ten visits in both
directions from the expanded
transfer routine. I
reconstructed 17920 quartet
transitions and 896 distinct
unordered pairs per layer. I
checked the coloring against all
original neighbors and the added
pairs.

I extracted the expanded CUDA 13
refinement routine into a C++
replay. I modeled shuffle and
reduction operations across 32
lanes and compared all 24
orientations and the selected
permutation against an
independent scalar sum. I used
two deterministic synthetic
distance tables and an all-tie
case. There were 24576 warp
updates and 589824 candidate
choices. The new term changed
the local decision 3175 times
compared with the same positions
and a zero coefficient. I also
tested coefficient two. These
local comparisons use synthetic
data. They cannot establish a
throughput gain.

The replay checked 768 signed
integer dot products with
reordered inputs and detected
twelve injected errors.
Optimized and sanitizer runs
agreed. The only changed CUDA 13
body is the ordering pass. Its
instruction count rises from 304
to 320 and it keeps 32 registers
without spilling. The 68
remaining bodies and all 68 CUDA
12 bodies match PR 2157. Both
host suites and the repository
checks passed. I used these
measurements.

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
