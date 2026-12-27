# Use overlapping shared matrix reads to initialize 48 accumulator words

I wanted to shorten the interval between a projection and the next regular fourth layer product. In my PR 2762 the compiler used 24 paired loads to initialize 48 registers. I tried replacing them with twelve matrix reads while keeping 80 late resets. I put the initial values in the upper 768 bytes of the second bias bank. Only the regular fourth layer uses this copy. Its own bias uses the first bank. The new copy starts 256 bytes beyond the beginning of the second bank, clear of the three row barriers.

The first 48 threads store four words each before the cluster synchronization. For each read the warp supplies 32 aligned row addresses. Each group of eight lanes supplies one matrix. Every adjacent pair of halfwords contains the two halves of the same initial value in order. I checked the address and register rules in the [PTX matrix load description](https://docs.nvidia.com/cuda/parallel-thread-execution/#warp-level-matrix-load-instruction-ldmatrix).

My first builds used the same address for every load. The compiler kept only one matrix read and inserted register copies. I discarded both. The new builds advance the origin by sixteen bytes per instruction. With 32 early words there are eight matrix reads and the whole square takes 4576 instruction slots. With 48 early words I see twelve successive groups of four registers starting at R104 through R148. The kernel takes 4568 slots against 4592 in the control. I chose 48. All twelve reads fall after the last projection product and before the wait in the instruction stream. They might still contend for shared bandwidth.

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
| [2762](https://github.com/Layr-Labs/tpow.fast/pull/2762) | 0x471 | 1310.845 | 1309.053 | 1416.49 | 364.52 | 0.7179 |
| [2449](https://github.com/Layr-Labs/tpow.fast/pull/2449) | 0x471 | 1311.754 | 1311.569 | 1416.49 | 365.77 | 0.2058 |
| [1984](https://github.com/Layr-Labs/tpow.fast/pull/1984) | 0x471 | 1310.151 | 1310.703 | 1413.45 | 366.62 | 0.2422 |

## Verification

Both builds use 168 registers with no spills. The regular closing square is the only one of 69 CUDA 13 kernels to change. All 68 CUDA 12 bodies match. I compared the barriers, transfer counts, reductions and signed products.

I extracted the shared writes, offsets and reset loops from both device expansions. The host model distinguishes the 1536 word positions across twelve possible matrix windows with tagged data before using identical initial values. It checks bank bounds and ownership. Each build then checks 196608 initialization sequences and 25165824 destinations and detects six injected faults per early vector per lane. The optimized, address sanitizer and undefined behavior sanitizer runs agree.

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
