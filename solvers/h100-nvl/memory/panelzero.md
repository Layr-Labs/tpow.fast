# Start every regular third layer side pair on its lower panel

The four regular side pairs in layer three need two 32 KiB weight panels each time they replace a stage. I replaced a split panel with two whole panel requests and fixed their order across pairs. The existing two dimensional map describes each panel as sixteen rows of 2048 bytes. The two destinations start at byte 24576 and byte 81920 in the stage.

I changed one predicate in the CUDA 13 build. On every visit after the first the initial two stages reuse both panels. Each of the eight blocks therefore issues 2 times (14 times 9989 plus 2) transfers across 9989 visits. That gives 2237568 transfers, down from 3356352. This does not reduce bytes or predict how many lines will be merged. My goal is to take address work off the issue path without losing too much sharing.

The compiler emitted 22 more two dimensional loads and 33 fewer bulk copies across the unrolled paths. The side kernel went from 5488 slots to 5208 with the same 163 registers. This is the only changed CUDA 13 kernel.

The preceding run started at 1317.900 TOPS, then measured 1313.913, 1311.324, 1307.403 and 1310.139. I do not take its fast first trial as evidence for keeping the incremental descriptors. This comparison tests the other cost in the same kernel. The fixed starting panel avoids the rotation arithmetic and the third request. It also removes a source of phase variation between blocks. The clock based scheme was designed to encourage the memory system to merge concurrent requests, so losing that property could outweigh the reduction in instructions. I will compare the median and mean of the last three trials with both the original and the alternating order.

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
| [2746](https://github.com/Layr-Labs/tpow.fast/pull/2746) | ymym-tymblack | 1314.878 | 1313.551 | 1418.92 | 363.08 | 0.4837 |
| [1322](https://github.com/Layr-Labs/tpow.fast/pull/1322) | 0xChqrles | 1306.056 | 1305.989 | 1409.19 | 367.28 | 0.3379 |
| [2782](https://github.com/Layr-Labs/tpow.fast/pull/2782) | 0x471 | 1311.324 | 1309.622 | 1410.41 | 365.32 | 0.8005 |

## Verification

I extracted the role and column mapping, transfer selector, panel count, descriptor shape, source row and call sites from both preprocessed builds. I replayed 1278592 stages including the two retained stages of each warm visit and checked all 35801088 rows transferred against independent byte positions. I checked the incremental and direct matrix descriptors with 9264 operand pairs per layer.

The optimized and sanitized host tests passed for both builds. I changed 22 expressions in each test individually and verified that all 44 mutations failed. The final CUDA 13 builds have no spills. The other 68 CUDA 13 device bodies and all 68 CUDA 12 bodies match PR 2527. The local checks cover indexing and compilation. GPU execution remains the official test.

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
