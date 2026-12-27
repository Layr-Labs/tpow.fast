# Initialize 48 accumulator words from constant memory around the projection

I returned to my PR 2527. The regular fourth layer squares have a short interval between the last main product and the next step zero. The same warp group runs a small projection and sets up the next 128 accumulators. In my control I found 32 scalar copies of the initial value before the projection wait and another 96 later. I wanted to shorten that sequence without changing any arithmetic.

I first tested a fixed vector address for every warp. The compiler chose uniform registers and additional moves. A version with 64 early resets spilled 16 bytes of stores and 24 bytes of loads. I discarded both. The new table has one extra vector. Odd numbered warps start one vector later so consecutive warps access overlapping ranges. All lanes in one warp still present the same address. Every element has the same initial value.

I built versions with 32 and 48 early words. The source requests vectors of four 32 bit words. The hardware instructions read two words at once. In the 48 word version one of the 24 reads precedes the first short product and 23 are interleaved with the projection before its wait. After the wait I count 80 immediate resets. The 32 word version has 16 reads and 96 late resets. I selected the 48 word version. It has 4560 instruction slots in the whole closing square kernel against 4568 in the other build and 4592 in the control. This count cannot tell me the latency of a constant cache access.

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
| [2061](https://github.com/Layr-Labs/tpow.fast/pull/2061) | espitau | 1307.454 | 1307.496 | 1412.47 | 369.36 | 0.2295 |
| [1984](https://github.com/Layr-Labs/tpow.fast/pull/1984) | 0x471 | 1310.151 | 1310.703 | 1413.45 | 366.62 | 0.2422 |
| [2352](https://github.com/Layr-Labs/tpow.fast/pull/2352) | 0x471 | 1310.572 | 1309.319 | 1411.42 | 366.39 | 0.4271 |

## Verification

Both candidates retain 168 registers with no spills. I compared all 69 device bodies in CUDA 13. One has the new code. Six differ only in relocated constant addresses and 62 match exactly. All 68 CUDA 12 bodies match PR 2527.

For both builds I extracted the active table and loop bounds after preprocessing. The host model checks 384 thread indices under 256 starting patterns in both branches, for 196608 sequences and 25165824 checked destinations per build. It checks every write and counts duplicates. I injected six faults per vector per thread, covering missing writes, alignment, another legal vector, an invalid address, a wrong value and a repeated write. Optimized and sanitized runs passed.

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
