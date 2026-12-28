# Choose reusable pages from paired load timings on seven groups of SMs

I am testing whether the small set of activation pages reused across the trial benefits from additional measurements during initialization. The timed kernels and math are unchanged from PR 2827. I have no local H100 result.

## Selection

On the five and ten page lists I group the 112 main SM ranks into seven groups of sixteen. Group g receives the report for page (r + 3g) mod 16 from its local rank r when the page exists. Each report uses twelve pairs of 128 byte lines. For iteration j the block number is (37 times (7j + g) plus 5) mod 256. The 84 block numbers per page are distinct because 37 is odd. They fit inside one 2 MiB page and use the same two lines within a block as in PR 2827.

I measure in alternating orders and compute the sum of six paired differences. Each is capped at 96 cycles in magnitude. I discard a pair if any of its four measurements is zero or at least 1200 cycles. The sign of the sum and the SM location determine the suggested side. One atomic OR per group records the result in four bits. Missing, tied or conflicting reports abstain. A nonzero sum gets a vote of one, increased to two from 96 cycles and three from 288 cycles. The host chooses side one only when the weighted total is positive. I also tested equal weights locally. These decisions affect placement only. The classification of the 30888 other pages stays as in PR 2827.

## Limits

These readings are correlated because the SMs share parts of the memory path. I could improve placement if different readers see different noise. The extra traffic at setup could also change the measurements, and consistency of the estimates alone would not demonstrate higher throughput.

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
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2827](https://github.com/Layr-Labs/tpow.fast/pull/2827) | 0x471 | 1315.115 | 1313.947 | 1419.93 | 362.78 | 0.5271 |

## Verification

I compared all eleven source files and the expanded host and device branches. Against PRs 2527 and 2827 only sample_act_pages changes in CUDA 13. I checked the four compiled clock intervals and that each comparison depends on its load. Both policies use identical device code and all 68 CUDA 12 bodies match PR 2527.

I replayed both loops with synthetic latencies and checked 4584960 reads plus their preceding writes against an independent calculation. This covered all 30888 regular pages and short lists of one to sixteen pages. I checked 16142 individual reports and 823543 vote combinations. Optimized and sanitized C++ runs agreed. I compiled and rejected 61 independent injected errors per policy. These checks do not model real cache latencies.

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
