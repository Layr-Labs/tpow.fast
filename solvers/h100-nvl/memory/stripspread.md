# Spread four simultaneous row groups across input sector bits

I went back to the exact solver code from my PR 2527. Four row groups request the same logical input panel pair. In the baseline the upper four bits of the sector number are the same in all four groups. I tested spreading these simultaneous requests without changing a single instruction in either GPU kernel that uses the table.

I only change the pair number for the purpose of finding its physical sector. I take its exclusive OR with five if the low group bit is set and fourteen if the high group bit is set. Each row group still has a permutation of all sixteen pairs. The two row bits remain recoverable from the sector number. The same parity calculation selects the home half. Both embedding stores and first layer loads read the resulting table.

I scored 256 combinations of two four bit masks. For a single step there are eight starts across four strips and two panels each. For each of the 28 choices of two sector bits I counted unordered pairs of starts with the same two bits. I also used the 56 choices of three bits. Across the two bit choices the count falls from 384 to 152 and across three from 500 to 168. I broke ties with the same tests on two and four consecutive aligned steps. Four choices minimize all six counts. I built two of them.

This is a distribution test. I do not know the exact GPU partition mapping. I expect at most a few TOPS if these simultaneous requests compete for the same resources. A more scattered address pattern could also cost locality.

A correction to the dependencies of my PR 2754. The retained ownership referred to the weight senders. My description of the dependency on PR 2527 also listed output ownership as unchanged. I did change the opening output columns per physical rank in PR 2754, as described in its experiment. I retained the row of each rank. In this experiment both row and column assignments are back at PR 2527.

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
| [2643](https://github.com/Layr-Labs/tpow.fast/pull/2643) | 0x471 | 1312.079 | 1313.082 | 1411.22 | 365.45 | 0.2291 |
| [2517](https://github.com/Layr-Labs/tpow.fast/pull/2517) | 0x471 | 1312.959 | 1312.330 | 1412.43 | 365.50 | 0.3444 |

## Verification

Both builds passed all 32 input page phase patterns, 6291456 lane writes, 12582912 vector reads, 16384 input requests and 65536 deliveries. The host simulator tested 33 successful setup paths and 28 failures including cleanup. I checked all 64 entries for each case and verified that 16384 single bit changes failed the independent address test. The optimized and sanitized runs agreed.

All 69 CUDA 13 device bodies and all 68 CUDA 12 bodies match PR 2527. I disassembled the host function that initializes the pages and confirmed that the two compiled choices and the control are distinct. The change is in the host table values supplied to the device.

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
