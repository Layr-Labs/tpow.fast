# Keep the regular third layer exchange live while streaming the second layer result

The second layer writes a large intermediate that the next launch needs. The regular third layer writes a much smaller rotating set of live buffers. I want to protect that exchange without promoting the long stream or changing the readers of the small supplemental pair.

I enable bit one of the CUDA 13 opening store selector. Each of three second layer routes requests evict_first on all four pairs of vector stores. The first layer keeps its prior policy. On the other side, I request evict_normal for regular third layer stores and evict_unchanged for the regular fourth layer reads. The supplemental third layer stores and their readers retain evict_first. NVIDIA describes these as [priority hints](https://docs.nvidia.com/cuda/parallel-thread-execution/#cache-eviction-priority-hints). They do not guarantee retention.

For a full launch there are 10296 opening visits and 9989 regular closing visits. Each of 307 packets contributes 32 steps in each supplemental block. At 49152 bytes per tile the second layer writes 32388415488 bytes. The regular third layer writes 31422676992 bytes and the two supplemental blocks write 965738496 bytes. These are logical bytes. How much traffic reaches memory depends on cache hits and writebacks.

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
| [2776](https://github.com/Layr-Labs/tpow.fast/pull/2776) | akki-rock05 | 1313.909 | 1313.017 | 1420.14 | 361.25 | 0.5251 |
| [2230](https://github.com/Layr-Labs/tpow.fast/pull/2230) | zereraz | 1312.483 | 1310.247 | 1413.04 | 365.95 | 0.8216 |
| [2192](https://github.com/Layr-Labs/tpow.fast/pull/2192) | zereraz | 1313.060 | 1313.151 | 1414.86 | 365.18 | 0.1772 |

## Verification

I extracted the turn programs, role selectors and visit expressions from both expanded builds. For each of the four opening routes I checked all eight stores per thread and their order relative to the producing operations. I checked the four closing selectors and all 10297 visit counts from zero through a full launch. Optimized and sanitized host tests passed in both versions. Eight intentional changes in each test were detected. I fixed an initial assertion that overlooked a preexisting unchanged priority expression for the third layer input.

Six expanded device lines change in the submitted version. The six affected CUDA 13 kernels keep their register counts, shared memory and counts of tensor operations, loads, stores, transfers and barriers. The large square closing kernel grows from 4592 to 4616 slots. The other five retain their lengths. There are no compiler spills. The other 63 CUDA 13 bodies and all 68 CUDA 12 bodies match PR 2527. GPU execution and sustained performance remain to be tested.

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
