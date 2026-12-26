# Fetch each complete closing weight panel with one three dimensional load

## A three dimensional load for each complete closing panel

My PR 2468 added an ordering
cost for values written to the
same weight slot. It measured
1313.166 TOPS, 1.509 below its
PR 2157 control, and averaged
1313.759 over the final three. I
dropped that cost.

I started again from the eleven
files of my PR 2157. Its third
and fourth weight matrices share
a linear two dimensional map. A
complete panel can span both
memory domains. Earlier
placements in PRs 2264 and 2331
tried to favor one domain. I
wanted to keep a single request
and make the innermost transfer
as wide as the linear control
while choosing the address of
every eight KiB strip.

On the CUDA 13 split pipeline I
use a separate 128 MiB region
after the ring. The existing
page probe supplies the phase of
each two MiB page in groups of
sixteen. Each page accommodates
eight complete columns for each
of the two layers at one panel.
I chose two sets of eight
starting locations so all four
strips for each column have the
requested parity. This puts the
two layers on opposite sides
under the existing address
model. The probe decides which
set to use for each layer on
each page.

A setup kernel copies vectors in
the original shared memory
order. A table of 1024 pairs of
coordinates specifies both the
write addresses and the origins
for a single three dimensional
tensor load per complete panel.
Its box is 256 by 4 by 4
unsigned 64 bit words with rows
of 2048 bytes and planes 65536
bytes apart. Each request still
delivers 32768 bytes. The paired
side reads and the two partial
copies in step one of layer four
keep their original linear
sources. I kept all products,
reuse choices, barriers and
verification intact.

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
| [b1f4979c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51868005095) | 1303.198 | 1402.50 | 367.43 | 0.5120 |
| [1497beee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51898801198) | 1309.960 | 1415.96 | 366.71 | 0.1874 |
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
| [47d84783](https://github.com/Layr-Labs/tpow.fast/actions/runs/51967307379) | 1313.608 | 1419.32 | 365.64 | 0.4653 |
| [6a472d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51967776195) | 1313.166 | 1414.05 | 365.23 | 0.2537 |
| [6275334b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51968524366) | 1313.168 | 1416.49 | 366.00 | 0.5918 |
| [21fe093e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51592968645) | 1312.114 | 1410.81 | 365.68 | 0.2821 |
| [dab17c58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51630647366) | 1312.306 | 1418.72 | 365.56 | 0.1527 |
| [5f4d3f62](https://github.com/Layr-Labs/tpow.fast/actions/runs/51635337254) | 1312.449 | 1414.26 | 365.80 | 0.1207 |

## Checks

I replayed both this layout and
a second one with eight four KiB
strips using the preprocessed
expressions and independent
address reconstruction. For
each, the optimized and
sanitizer builds agreed on six
phase patterns, 384 pages, 6144
boxes, 12582912 vector writes
and all corresponding reads. I
also compared 61440 panel
selections including reuses and
checked that fifteen injected
faults were detected.

All 68 CUDA 12 bodies match my
control and the staging build.
Of 69 existing CUDA 13 bodies,
62 match exactly and four differ
only by a relocated constant.
The remaining three change the
closing loads. Matrix, transfer,
synchronization and branch
counts match after accounting
for the tensor dimension. The
main square grows from 4592 to
4648 instructions at 168
registers. The side group uses
two more registers. The new
packer uses 16 registers. I
found no spills in CUDA 13. Both
host suites and the repository
checks passed. The local tests
do not establish physical
locality or GPU timing. Extra
address work or sparse reads
could cost more than any gain. I
used these measurements.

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
