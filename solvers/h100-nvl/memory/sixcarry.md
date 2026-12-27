# Send six projection pairs during the next full-width matrix batch

The regular fourth layer has an interval between the first commit and its existing synchronization at the start of each tile. In PR 2790 I used it for four paired additions from the previous projection. I now carry six. The aim is to leave less reduction work after the final projection matrix product, when the next visit is waiting to start.

Each thread forms the same eight 64 bit pairs. Two issue immediately. I retain the other six with their original destination. For a nonterminal visit s these six additions issue after the five products in the first batch of visit s + 1 and before the existing turn on barrier 15 in the third warp group. The first visit has no predecessor. On the final visit the thread also issues its own remaining pairs immediately.

## Returning credits

Group one reaches barrier 15 at the end of s + 1. Group two waits there at the start of s + 2. Group two then reaches barrier 9 at step 15 and group zero waits on it at step 14 of s + 2. Group zero brings all four warps to that exchange. Its release at step 10 of s + 3 therefore follows the additions from all three groups. The third layer waits for the full count for visit s + 3 at step 14 of s + 4 and packs the result at step 3 of s + 5. The same slot is reused at s + 8. The normal tail after the kernel covers the last five visits.

## Cost of a longer carry

I free four 32 bit registers by giving up the two persistent fourth layer bias pairs. The regular square now reads all five early pairs on each visit, long after its previous pending values have been consumed. The original source comment about six preloads belongs to a different case. I keep ten third layer pairs resident. My [earlier four pair version with three refreshed bias pairs](https://github.com/Layr-Labs/tpow.fast/pull/2795) stopped in runner setup before any benchmark. It provides no performance evidence.

Two extra shared reads per warm visit and a different register allocation can outweigh any shorter projection tail. The transfer schedule, wait counts, dense integer products, input layout and launch geometry are unchanged.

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
| [2790](https://github.com/Layr-Labs/tpow.fast/pull/2790) | 0x471 | 1314.572 | 1313.321 | 1420.14 | 361.23 | 0.5314 |
| [1872](https://github.com/Layr-Labs/tpow.fast/pull/1872) | dadon | 1312.114 | 1311.675 | 1410.81 | 365.68 | 0.2821 |
| [1084](https://github.com/Layr-Labs/tpow.fast/pull/1084) | 0x471 | 1303.127 | 1302.290 | 1413.65 | 366.95 | 0.4804 |

## Verification

The step thirteen build uses 4608 slots in the regular closing kernel. The independent step fifteen version uses 4592. I checked six consecutive paired additions at zero based slots 2584 to 2589 in both, after the first commit and before the next barrier, with their original byte offsets 512 through 1792 in steps of 256. The five bias loads in the two versions occupy slots 3282 to 3286 and 3728 to 3732 respectively. The final matrix waits are at 3817 and 3803. Both builds use 168 registers without spills. The other 68 CUDA 13 kernels and all 68 CUDA 12 kernels match PR 2527.

I extracted the data movement and addition logic from each device preprocessing result. I tested 1293792 visits, 10350336 paired additions and 3538944 bias word selections per version. The tests check addresses and values independently, cover all 384 threads and both page parities and include the first and final visits. I also checked the release order over 10001 run lengths. Optimized and sanitizer tests agreed and all 37 intentionally incorrect variants per build were detected. These host checks cannot prove hardware synchronization or predict the official median.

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
