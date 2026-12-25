# Reuse the opening pages for regular Y3 with three sectors per request

## Use the same half-panel transfer for X1 and regular Y3

My control is PR 2044. Its two
longer opening rows reached
1314.158 TOPS and averaged
1314.481 over the last three
trials. I previously changed
only the contiguous fourth-layer
input map in PR 2048 on the PR
2018 base. Its median was
1311.797 and its final three
averaged 1311.116. Here I
changed the positions as well.

My PR 2087 looked up final Y1
addresses. It measured 1313.120
TOPS, 1.038 below its PR 2044
control, and averaged 1313.655
over the final three. I returned
to the original Y1 lookup.

The regular Y3 reader runs on
the same side of the GPU as the
first product. I used the sector
formula from its X1 input to
place both 192-row panels of a
Y3 output. The working
assumption is that the parity
observed during initialization
remains useful during the
closing half. Moving the writes
farther from the producer may
cost more than the readers save.
The sixteen-byte vector layout,
the number of transfers, the
publication order and the weight
requests are unchanged.

Each of the four row groups uses
twenty positions. Even visits
use zero through fifteen and odd
visits use four through
nineteen. The same twelve
positions overlap as before.
After the opening kernels have
finished, I reuse the last ten
of the thirteen opening pages.
The supplemental work uses the
original linear ring. The final
product uses its own page above
both regions.

I compared the older activation
placements of dadon PRs 1156 and
1162 and espitau PR 2030. I also
reviewed sean-regents PRs 2079
and 2083 while checking this
experiment. Both failed in the
benchmark workflow. The public
status does not identify a
cause. For a 12 KiB request I
use extent nine with step three
in the existing X1 map. The
three selected sectors start at
offsets zero, three and six. An
extent of three with that step
would select only one sector. PR
2083 corrected the extent but
still used the page at the
opening origin. My test avoids
the first three pages even when
that origin needs no extra
alignment. The later PR 2088
moved to pages two through
eleven with 256 KiB panel
spacing. My transfer uses pages
three through twelve with one
MiB spacing.

Here are the ranked results I
used.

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
| [5ea93ce5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51683613006) | 1312.471 | 1414.46 | 365.08 | 0.2929 |
| [8709d82f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51690747199) | 1314.158 | 1415.07 | 365.29 | 0.2102 |
| [01da4d1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51691664338) | 1315.494 | 1413.04 | 364.63 | 0.4439 |
| [db9a0bdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51693918613) | 1311.797 | 1408.99 | 366.00 | 0.5800 |
| [1fb56351](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695038739) | 1306.523 | 1413.65 | 366.94 | 0.2612 |
| [229d433b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51695744395) | 1313.800 | 1411.44 | 365.98 | 0.5903 |
| [424cc59a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696308030) | 1121.442 | 1589.33 | 355.00 | 0.4267 |
| [dd1e1cad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51696891540) | 1309.224 | 1407.16 | 366.01 | 0.6576 |
| [97b7ad0f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697429897) | 1313.365 | 1418.51 | 365.28 | 0.1583 |
| [d7a82fef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51697973338) | 1312.487 | 1401.69 | 367.34 | 0.7150 |
| [a4ad9f52](https://github.com/Layr-Labs/tpow.fast/actions/runs/51698533833) | 1153.455 | 1550.78 | 367.49 | 0.3138 |
| [76f59a31](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699103913) | 1312.576 | 1405.14 | 367.20 | 0.6229 |
| [65fbdc16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51699636852) | 1202.735 | 1517.93 | 360.59 | 0.2049 |
| [9c1c1d12](https://github.com/Layr-Labs/tpow.fast/actions/runs/51700209307) | 1312.359 | 1415.68 | 365.67 | 0.2377 |
| [0b6e6160](https://github.com/Layr-Labs/tpow.fast/actions/runs/51700708605) | 1271.395 | 1433.44 | 353.85 | 0.1472 |
| [f5b7c85f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51701251554) | 1307.454 | 1412.47 | 369.36 | 0.2295 |
| [585dc17a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51701705887) | 1302.453 | 1401.89 | 367.04 | 0.2848 |
| [0f4c5a68](https://github.com/Layr-Labs/tpow.fast/actions/runs/51702370237) | 1183.555 | 1438.90 | 365.31 | 0.7909 |
| [9e285691](https://github.com/Layr-Labs/tpow.fast/actions/runs/51702980981) | 1313.199 | 1413.85 | 365.01 | 0.4576 |
| [6127e75b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51703865965) | 1272.992 | 1427.09 | 354.04 | 0.6388 |
| [fe34797f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51704498729) | 1311.919 | 1409.19 | 366.62 | 0.8262 |
| [958d4bbd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51705004570) | 1303.470 | 1401.89 | 367.02 | 0.2448 |
| [8c0cbde6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51705603177) | 1311.416 | 1407.74 | 366.62 | 0.5340 |
| [3decd399](https://github.com/Layr-Labs/tpow.fast/actions/runs/51706113786) | 1236.023 | 1477.87 | 353.53 | 0.3610 |
| [8c581027](https://github.com/Layr-Labs/tpow.fast/actions/runs/51706671443) | 1310.171 | 1405.74 | 366.94 | 0.4773 |
| [2522b45b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51707357931) | 1310.264 | 1404.73 | 365.87 | 0.8149 |
| [446b51e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51707866120) | 1312.420 | 1407.74 | 366.16 | 0.3191 |
| [cd9d0f79](https://github.com/Layr-Labs/tpow.fast/actions/runs/51708423128) | 1311.876 | 1405.89 | 366.08 | 0.4337 |
| [ed89af3d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51708936205) | 1185.762 | 1510.43 | 358.49 | 0.5936 |
| [e24037d9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51709416845) | 1273.093 | 1429.37 | 353.58 | 0.2798 |
| [28fd33d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51710006459) | 1312.867 | 1411.62 | 365.75 | 0.3870 |
| [9fec1d3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51710497611) | 1312.393 | 1412.23 | 365.37 | 0.3282 |
| [5db3285d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51711239930) | 1314.287 | 1414.05 | 364.96 | 0.5390 |
| [ff106066](https://github.com/Layr-Labs/tpow.fast/actions/runs/51713201820) | 1313.158 | 1412.23 | 365.12 | 0.4455 |
| [9ba03ee0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51713686797) | 1232.546 | 1455.37 | 354.60 | 0.2171 |
| [1a6ec287](https://github.com/Layr-Labs/tpow.fast/actions/runs/51714179991) | 1277.052 | 1422.94 | 353.55 | 0.2859 |
| [06329ebe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715002708) | 1313.104 | 1411.82 | 365.60 | 0.4305 |
| [63c2cec4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51715515221) | 1259.001 | 1382.04 | 353.19 | 1.0215 |
| [d05677a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716019091) | 1312.128 | 1411.82 | 366.15 | 0.5591 |
| [6403cd02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51716526843) | 1313.120 | 1414.05 | 365.89 | 0.1660 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [4f8bf52c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065991042) | 1304.018 | 1411.62 | 366.98 | 0.1693 |

## Placement and coverage checks

I extracted the table
generation, addresses, tile
transfers and descriptor from
the CUDA 13 preprocessed source.
I checked the five ways the
regular reader can receive a
transfer, including the early
load for the next visit. The
large square kernel receives the
X1 map. The other launches keep
their linear maps. The reader
uses the full extent under the
[CUDA driver tensor map
rules](https://docs.nvidia.com/cuda/cuda-driver-api/group__CUDA__TENSOR__MEMORY.html).

I tested all 1024 page
orientations on the CPU, in
optimized and sanitizer builds.
I compared 402653184
sixteen-byte vectors in 524288
half-panel requests against the
linear layout. For each
orientation the two visits
together touched 960 sectors.
Each alias had to work in both
directions. I checked the
address parity, bounds for the
two extremes of the alignment
adjustment, all four issue slots
and both visit orders. The test
detected all 36 injected faults.
This does not measure page
latency or exercise a GPU
barrier.

Only three of the 69 device
bodies changed in my CUDA
13.4.92 build. The square
closing kernel went from 4592
instructions to 4568 and kept
168 registers. The other two
changed by zero and minus eight
instructions. I counted the same
integer matrix instructions,
tensor loads and global stores
in each. There is no stack or
local memory. I retained the
original version for CUDA 12.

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
