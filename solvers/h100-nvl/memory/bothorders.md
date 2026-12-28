# Balance the two load orders before choosing activation pages

I am testing whether measuring both load orders consistently helps put the activation and ring pages near the intended readers. This is a placement experiment. It does not change any matrix arithmetic. I have no local H100 result.

## Why pair the two orders

In my CUDA 13 build of PR 2527 the even iterations read both words before taking two pairs of adjacent clock readings. At the source level the two paths had the same calls in different orders. I choose both pointers before calling the timing routine and make exactly two unconditional calls in each iteration. Each call now brackets its own load. This is the change I tested on the earlier branch in PR 2055.

The new step is to treat each consecutive pair of iterations as one observation. For the even iteration I read B then A. For the odd iteration I read A then B. Let E and O denote the first duration minus the second in the respective orders. The estimate O minus E adds both A times and subtracts both B times. A fixed excess latency of the first measurement cancels. Noise can still change either reading. I ignore the pair if any of the four durations is zero or at least 1200 cycles. Otherwise I bound the contribution to the interval from minus 96 to plus 96. This leaves a difference of 48 cycles per comparison at full weight. A second version uses the sign of the paired difference only. I chose the bounded sum to keep the size of small differences.

## Work and correctness

There are still twelve iterations, two stores and two reads per iteration. No extra initialization pass, wait or temperature test is needed. The twelve 8 KiB origins on each page are distinct. Each pair of 128 byte lines differs by 4096 bytes within its origin. When the evidence ties, including when all pairs are discarded, I use the existing nonnegative case. The result influences physical addresses only. The page assignment is used consistently in the code that writes and reads the data. A poor decision can still slow the computation or disable this placement path.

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
| [2055](https://github.com/Layr-Labs/tpow.fast/pull/2055) | 0x471 | 1312.487 | 1309.184 | 1401.69 | 367.34 | 0.7150 |

## Verification

I compared all eleven source files, reversed the two guarded edits, and compared the preprocessed host and device branches. The only CUDA 13 device body that changed against PR 2527 was sample_act_pages. I checked the compiled clock, load, dependent comparison, clock order for both measurements and the load dependency at the comparison. The other 68 bodies matched, as did all 68 CUDA 12 bodies.

I ran the preprocessed loop with simulated durations in optimized and sanitized C++ builds. The tests covered all 30888 regular pages and ten other lengths including five and ten pages. They used 24 timing profiles, both halves, invalid samples, ties, high first-load costs, large outliers and saturation. I checked every written line and the partial sum after each iteration against an independent calculation. I also compiled and rejected 26 separate injected errors per variant. These tests do not model hardware latency or establish the quality of the placement decisions.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
