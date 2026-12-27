# Place all six groups of a third layer panel at a fixed pitch

The regular third layer stores partial activations that the fourth reads from several clusters on the other half of the GPU. I want to put all six sectors of each panel on the reader's side with a uniform stride between sectors. That can save traffic on later reads at the cost of more expensive stores. The setup probe predicts locality. I have no measurements of the physical traffic.

I use the nine pages that are available after the opening half and before the projection page. The supplemental output previously overlapped the first two of those pages. Its linear writer and reader now both use the beginning of the original six MiB area, with the whole three MiB reservation still below the new regular base. I did not increase the device allocation. The opening and closing launches retain the same stream dependencies.

For a pair of 24 KiB panels, the first sector starts at q. The next five begin at q plus 3, 6, 9, 12 and 15 in units of 4 KiB. Add 256 to each position for the second panel. Over all q from zero through 240, there are exactly nine starts for each choice of the measured page phase with all twelve sectors on the desired half according to the existing address model. I use these two lists. A page holds nine pairs, so nine pages hold the 80 positions that are needed with one unused.

The four row groups each use twenty positions. Even visits use positions zero through fifteen. Odd visits use four through nineteen. The first twelve steps still cover the shared positions. I kept the original panel sequence, multicast masks, bytes announced to each barrier and the turn credit. The three writer groups can all use the same second store displacement of 12288 bytes. The middle group in PR 2355 needed its own displacement. Every 12 KiB request is a three dimensional tensor load. I use the existing encoder with 256 eight byte elements per row and two rows per sector.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1937](https://github.com/Layr-Labs/tpow.fast/pull/1937) | Meganpark980320 | 1312.091 | 1312.650 | 1410.81 | 365.95 | 0.3046 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [1916](https://github.com/Layr-Labs/tpow.fast/pull/1916) | dadon | 1311.238 | 1311.551 | 1412.03 | 365.40 | 0.1786 |
| [1177](https://github.com/Layr-Labs/tpow.fast/pull/1177) | patternrecognition9-del | 1306.368 | 1305.879 | 1410.61 | 367.08 | 0.2132 |
| [1921](https://github.com/Layr-Labs/tpow.fast/pull/1921) | LotorSec | 1311.504 | 1312.282 | 1413.04 | 366.10 | 0.4532 |
| [1945](https://github.com/Layr-Labs/tpow.fast/pull/1945) | Meganpark980320 | 1313.038 | 1313.503 | 1414.46 | 365.42 | 0.2465 |
| [1956](https://github.com/Layr-Labs/tpow.fast/pull/1956) | 0x471 | 1313.334 | 1312.964 | 1415.07 | 365.34 | 0.1894 |
| [1964](https://github.com/Layr-Labs/tpow.fast/pull/1964) | zereraz | 1313.522 | 1313.963 | 1413.04 | 365.74 | 0.2343 |
| [1805](https://github.com/Layr-Labs/tpow.fast/pull/1805) | LotorSec | 1312.578 | 1312.346 | 1415.88 | 364.93 | 0.4705 |
| [2018](https://github.com/Layr-Labs/tpow.fast/pull/2018) | zereraz | 1314.096 | 1314.502 | 1412.43 | 365.21 | 0.2055 |
| [2004](https://github.com/Layr-Labs/tpow.fast/pull/2004) | zereraz | 1313.300 | 1313.564 | 1413.85 | 365.95 | 0.2475 |
| [2044](https://github.com/Layr-Labs/tpow.fast/pull/2044) | 0x471 | 1314.158 | 1314.481 | 1415.07 | 365.29 | 0.2102 |
| [2487](https://github.com/Layr-Labs/tpow.fast/pull/2487) | 0x471 | 1313.282 | 1313.681 | 1415.07 | 364.79 | 0.2229 |
| [2489](https://github.com/Layr-Labs/tpow.fast/pull/2489) | 0x471 | 1315.439 | 1314.946 | 1421.96 | 364.41 | 0.4002 |
| [2263](https://github.com/Layr-Labs/tpow.fast/pull/2263) | AbdulRashidReshamwala | 1314.522 | 1311.986 | 1414.26 | 365.33 | 0.8157 |
| [2518](https://github.com/Layr-Labs/tpow.fast/pull/2518) | 0x471 | 1315.096 | 1313.993 | 1418.31 | 363.07 | 0.6083 |
| [2527](https://github.com/Layr-Labs/tpow.fast/pull/2527) | 0x471 | 1315.446 | 1314.597 | 1417.30 | 362.76 | 0.5025 |
| [2090](https://github.com/Layr-Labs/tpow.fast/pull/2090) | 0x471 | 1311.733 | 1311.756 | 1414.66 | 365.94 | 0.3717 |
| [2355](https://github.com/Layr-Labs/tpow.fast/pull/2355) | 0x471 | 1311.091 | 1311.983 | 1412.67 | 366.13 | 0.2170 |
| [2481](https://github.com/Layr-Labs/tpow.fast/pull/2481) | 0x471 | 1312.335 | 1310.893 | 1415.75 | 365.63 | 0.7762 |

## Verification

I built two orientations. I selected the one that aims for the fourth layer. The alternate placement uses the opposite phase on each page. Host setup supplies different starting sectors and both builds have identical GPU code. I kept the second choice offline.

For each choice I enumerated all 512 assignments of phase bits on the nine pages. I compared 201326592 vector stores with their reads from 262144 regular requests using the device expressions. The test checks addresses against an independent enumeration of legal starts, all 960 logical sectors, overlap between adjacent visits, the five reader sites, the linear supplemental area and the two extreme alignment offsets. I also used 35 deliberate errors per placement. The host checks detected each one.

Three of 69 CUDA 13 device bodies change from PR 2527. The square kernel has 4568 instruction slots versus 4592. Thirteen static two dimensional transfer instructions became three dimensional. The combined count is unchanged. The middle kernel still has 2224 instruction slots. The side kernel has 5480 versus 5488. The three register counts are 168, 155 and 163 as in the control. I found no spills in the CUDA 13 builds and all 68 CUDA 12 bodies match. Host checks cannot verify locality, synchronization or the performance cost of the new addressing on the device.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
