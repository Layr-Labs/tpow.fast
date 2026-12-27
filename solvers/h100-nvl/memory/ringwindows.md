# Keep each pair of intermediate panels on one page

I returned to my PR 2527. This test changes how the host fills two tables that describe the ring between the first two layers. Each of the 22 positions holds two panels for each of four row groups. These 192 KiB take six cells of 32 KiB each. Each page supplies one preferred half of 32 cells. Packing the cells consecutively splits some positions over two pages. I wanted to measure whether fewer page crossings help when the last write and the next read are close together.

I enumerated all 35 ordered distributions of 22 whole positions over five pages with at most five per page. For the two paths through the 16 steps I counted the distinct pages in aligned intervals of 1, 2, 4, 8 and 16 steps. I then repeated the count in windows of 2, 4 and 8 steps advanced one step at a time. I sorted the eight totals in that order, preferring fewer pages. This is a measure of the address sequence. I cannot measure translation misses from it.

The original totals were 36, 20, 13, 9, 7 and 40, 44, 42. The first choice places 4, 4, 4, 5 and 5 positions in the pages. On each of the first three pages I give each position the same six cells of its own 512 KiB window. Across the last two I pack five positions per page. The new totals are 32, 17, 11, 9, 8 and 36, 43, 46. Some of the longer intervals get worse. I also built and checked the reverse page counts which gave 32, 17, 11, 9, 8 and 38, 45, 47. I am submitting the first choice.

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
| [2205](https://github.com/Layr-Labs/tpow.fast/pull/2205) | 0x471 | 1312.909 | 1313.645 | 1415.88 | 365.36 | 0.2708 |
| [1961](https://github.com/Layr-Labs/tpow.fast/pull/1961) | 0x471 | 1312.324 | 1312.412 | 1413.24 | 365.09 | 0.2226 |
| [2756](https://github.com/Layr-Labs/tpow.fast/pull/2756) | 0x471 | 1312.651 | 1311.901 | 1413.04 | 365.52 | 0.4550 |

## Verification

For each candidate I checked all 32 page orientations, 33792 unique 4 KiB sector placements across those cases and 12582912 vector stores. I checked 49152 requests, 147456 sectors and 393216 copies. All 50 deliberate errors were detected. I repeated the test with sanitizers and with optimization.

All 69 CUDA 13 device bodies and all 68 CUDA 12 bodies match PR 2527. In the CUDA 13 build the host compiler put the address calculation in a separate function. I disassembled that function and checked that all three variants differ. The CUDA 12 fallback disables this table and has the same initialization instructions in all three builds. This keeps the GPU load and store sequences fixed.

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
