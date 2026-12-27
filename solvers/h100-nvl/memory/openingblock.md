# Load two opening panels with a single weight transfer

I kept the page selection of PR 2765 and changed both sides of the transfer. I put two 24 KiB inputs at the start of a stage, then two 32 KiB weights. The input pieces still go to the same recipients. On the regular paths just one of the two previous senders issues the combined weight request. The even row selected by the stage already waits for returns from the entire column. I kept both old senders in the return protocol. On the side path one local transfer supplies both weights.

The selected version uses a three dimensional map. A row is two adjacent 2048 byte pieces. A pair has sixteen rows at a pitch of two MiB. The first eight pages supply the even panel and the next eight supply the odd panel. I took the even sector coordinate of PR 2765 and divided by two to form the new 4096 byte coordinate. The old low bit is no longer needed. Each of the two copies of the pair index still contributes the same parity under the placement model.

I compared a two dimensional map with 32 rows at a pitch of one MiB. An early draft incorrectly applied the 4096 byte rule to 2048 byte sectors. The address test caught the phase error. I corrected the formula by folding the untapped high bit into the free low bit. I also repaired a misplaced conditional in the CUDA 12 fallback before either build could be submitted. The main square has 3952 slots with the three dimensional map and 3968 with the two dimensional one. The side path takes 8272 and 8280 respectively. I selected the three dimensional map.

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
| [2743](https://github.com/Layr-Labs/tpow.fast/pull/2743) | 0x471 | 1313.175 | 1313.237 | 1413.04 | 364.91 | 0.2513 |
| [2765](https://github.com/Layr-Labs/tpow.fast/pull/2765) | 0x471 | 1314.298 | 1312.195 | 1417.09 | 364.16 | 0.6471 |
| [2197](https://github.com/Layr-Labs/tpow.fast/pull/2197) | espitau | 1312.448 | 1312.307 | 1413.24 | 366.08 | 0.2343 |

## Verification

I checked the two slots, alternating K order, weight reuse and transfer lengths over 65536 stages and 1572864 pairs of tensor descriptors per version. The model checks the exact activation and weight destinations, 2352 deliveries of individual regions, 720 returns and 40 deliberately missing returns. It checks 12582912 packed vectors, 3072 combined transfers and 27648 wrong addresses. I checked page selection and cleanup on 110 simulated setup failures. I also modified the test program in eight ways per build. Two fail static checks and six fail runtime checks in each. The unmodified optimized and sanitized runs passed.

Against PR 2527 the two opening kernels, the side path and the packer change. The other 65 CUDA 13 bodies and all 68 CUDA 12 bodies match. I found no spills. The square keeps 166 registers. The regular kernel has the same number of static multicast sites for weights as PR 2765. Only one sender per column uses them at each step that needs weights. The side path goes from fourteen weight instructions to seven.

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
