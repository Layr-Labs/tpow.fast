# Return only the necessary opening credits for paired weights

My last opening experiment reduced weight issuers to one per column but both former senders still waited for the whole column. Here I changed the return protocol in the 4 by 4 and 4 by 2 opening kernels. The weight issuer waits for the same peers as before. Other blocks only collect credits from their row. The barrier among three warp groups and both physical sets of empty barriers stay in place.

In a square, lanes one to three return to the three row neighbours. Lane zero also sends to the column issuer on the first slot and lane four does so on the second. The issuer still collects seven votes including itself. The other three rows collect three each. In the middle, each block always sends to its one horizontal peer. The selected issuer collects the three other column votes. The square drops from 80 to 64 messages per stage and the middle from 20 to 14.

I compared the fixed even row from PR 2768 with one that alternates between neighbouring columns. The fixed choice keeps the square at 3952 slots and 166 registers. The other has 4024 and 167. The middle uses 1720 slots against 1744. I chose fixed rows and left the edge and closing kernels untouched.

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
| [2765](https://github.com/Layr-Labs/tpow.fast/pull/2765) | 0x471 | 1314.298 | 1312.195 | 1417.09 | 364.16 | 0.6471 |
| [2197](https://github.com/Layr-Labs/tpow.fast/pull/2197) | espitau | 1312.448 | 1312.307 | 1413.24 | 366.08 | 0.2343 |
| [2768](https://github.com/Layr-Labs/tpow.fast/pull/2768) | 0x471 | 1313.006 | 1312.074 | 1415.68 | 364.10 | 0.5889 |

## Verification

I extracted the device return logic, stage setup and addressing functions for both variants. A host test checked the individual senders, counts and destination sets across all 384 threads. Across the two square roles and the middle, two iterations and two slots now use 568 credits compared with 720. I tested 40 missing acknowledgments from weight consumers and also removed each expected vote from the mask in turn.

I built a partial order of issues and retirements for 64 consecutive stages on both shapes. For 1488 buffer waits I checked the empty barrier index and phase. I checked 5968 deliveries after the initial two stages against previous reads. For all 4680 returns from the fifth stage onward I checked that the preceding wait on the same barrier must have occurred. The model assumes the local warp group barriers and hardware completion semantics.

The address tests covered 12582912 packed vectors, 3072 combined loads, 27648 bad addresses, 65536 stages and 1572864 pairs of tensor descriptors. Both optimized and sanitized host tests passed. I introduced ten separate errors in each test program. All twenty were detected. Relative to PR 2768, 67 CUDA 13 bodies and all 68 CUDA 12 bodies match. I saw no spills. The middle now uses 165 registers, up from 163.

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
