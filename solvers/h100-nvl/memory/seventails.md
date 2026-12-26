# Fit the opening pairs in seven pages with eight remote tails

## Fill the unused input sectors with 64 tails

My PR 2374 reset all
accumulators of the mixed
closing pair from registers. It
measured 1305.061 TOPS, 9.614
below its PR 2157 control, and
averaged 1304.065 over the final
three. I restored the PR 2157
closing path to isolate the
opening layout.

I kept the X1 producers, both 4D
box shapes and the 22 Y1
positions per row group of my PR
2157. The result page stays
separate. My PR 2152 used eight
opening pages and two 12 KiB
input sends per panel. My PR
2155 shared space with the
result slots. Those tests
reached 1311.335 and 1311.364.
In [PR
2270](https://github.com/Layr-Labs/tpow.fast/pull/2270)
zereraz moved all Y1 positions
to the other side. Its median
was 1311.255. Here I use seven
opening pages, leave all X1 and
most Y1 on their preferred side,
and preserve the original 16 KiB
plus 8 KiB sends.

I count 64 input pairs and 88
output pairs. At twelve sectors
per pair they require 1824
sectors. Seven pages offer at
most 1792 sectors on one side. I
use all 1792. Only 32 go to the
other side.

Each X1 pair leaves one tail
position unused, 16 sectors from
the input tail. I place the
first sixteen Y1 tails for each
row group there. Three more
pages contain 96 full positions.
I use 88 for the first 128 rows
of Y1 and eight for two tails
each. The remaining eight tails
of 64 rows correspond to pair
indices 20 and 21 in each row
group. They are used only on
alternate visits. I reverse
sector bit five for those tails.
They account for 32 sectors out
of 1536 Y1 sector reads across
one even and one odd visit. The
head ring follows on its own
page. This is a trade between a
smaller footprint and possible
remote traffic or contention.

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
| [7bc8b8a0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51750220109) | 1311.335 | 1406.10 | 368.59 | 0.4281 |
| [d9b21900](https://github.com/Layr-Labs/tpow.fast/actions/runs/51751960024) | 1311.364 | 1406.71 | 365.76 | 0.4826 |
| [afc01865](https://github.com/Layr-Labs/tpow.fast/actions/runs/51753097130) | 1314.675 | 1418.92 | 365.00 | 0.1389 |
| [1f1e6ae5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51871859339) | 1311.255 | 1413.24 | 365.77 | 0.4356 |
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

## Checks

I replayed the actual
initialization code, stores and
box coordinates in the device
expansion. I checked every
possible page parity mask. Per
mask I checked all 1824 occupied
sectors, every sixteen-byte
store and both row parities of
the reader. A separate
calculation used the panel,
warp, lane and physical row to
check the address. It also
checked the mask, the ten
positions reused across visits,
the separate result page and the
allocation bound across all
16384 origin residues aligned to
128 bytes.

The seven-page test covered 128
masks, 59768832 vectors and
294912 sector reads. A local
four-page comparison used 16
masks and 7471104 vectors. It
moved all 88 Y1 heads and 24
tails to the other side. The
original nine-page control
covered 512 masks and 239075328
vectors. Each check caught 13
injected faults in optimized and
sanitizer builds. I checked all
three changed regions of the
CUDA 13 host and device
expansions and all six source
hunks including comments.

All 69 CUDA 13 kernel bodies and
all 68 CUDA 12 bodies matched PR
2157, including the staged CUDA
12 build. The host tables and
tensor map extents change. Both
eight-unit host tests passed.
The models do not measure actual
L2 traffic, latency or
throughput.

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
