# Pair the closing weights in a single multicast per column

I tested whether a single 64 KiB weight request helps across the third and fourth layers of the main squares. Each 112 KiB stage holds both 24 KiB inputs followed by two 32 KiB weight panels. This lets me use one three dimensional map for both matrices at their original linear addresses. A 2048 byte row, sixteen rows per column and sixteen columns per panel give a 512 KiB pitch between panels. The second matrix starts 32 panels later. There is no new pack step.

For the ordinary paired transfers one of the two previous senders in each column issues the request whenever that step needs weights. The last fourth layer transfer still uses separate early and late halves. I tested both choices with the same compiler. Rows zero and two gave 4520 instruction slots against 4528 with rows one and three. I selected rows zero and two. Both senders still receive the original returns. The destinations receive the same number of bytes as in PR 2527. The two input pieces in each panel keep their own issuers.

I changed both directions of the descriptor updates, the split and retained pieces of the fourth layer and the projection weight store and read. The projection now uses the last 8192 bytes of the second input at offset 40960 in the second stage. The first input still starts at zero in its stage.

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
| [2197](https://github.com/Layr-Labs/tpow.fast/pull/2197) | espitau | 1312.448 | 1312.307 | 1413.24 | 366.08 | 0.2343 |
| [2768](https://github.com/Layr-Labs/tpow.fast/pull/2768) | 0x471 | 1313.006 | 1312.074 | 1415.68 | 364.10 | 0.5889 |
| [2764](https://github.com/Layr-Labs/tpow.fast/pull/2764) | 0x471 | 1304.294 | 1304.368 | 1406.15 | 365.41 | 0.4453 |

## Verification

I checked the coordinates and destinations of 4194304 eight byte weight words, 131072 stages and 9437184 pairs of tensor descriptors in each version. The host model checks 160 return credits, 32 deliberately missing credits, 192 receive regions and the projection layout. My first local draft had two obsolete addresses in the final fourth layer transfer. I corrected them and expanded the test to cover 1024 deliveries in that path, including the early and late transaction totals and both iteration parities. Both optimized and sanitized host tests passed. I introduced eleven separate errors into each test program, including both obsolete addresses. The assertions caught all twenty two.

The compiled CUDA 13 square keeps 168 registers. It has 4520 instruction slots compared with 4592 in PR 2527. Nineteen static multicast sites change from two to three dimensions. Only one weight sender per column uses each site. I checked the separate counts of the existing three dimensional sites and the unchanged byte counts expected at the barriers. The other 68 CUDA 13 bodies and all 68 CUDA 12 bodies match PR 2527. I found no spills.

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
