# Carry four projection additions into the regular five product batch

A separate matrix launch with an early stage wait did poorly in PR 2789. The original regular schedule already commits a group of five full width products at the start of the next fourth layer visit. The next three products use the same accumulators. I wanted to issue four additions from the previous projection in the interval between those batches, with no change to the matrix work or the count of waits.

Each lane forms the eight original 64 bit pairs. It sends the first four additions and retains the other four values and the original destination. The first visit has no previous result. On every subsequent visit the saved additions issue after the first commit and before the existing turn on barrier 15. The last visit also sends its own remaining four pairs before leaving. The code computes the destination once for the actual producing visit. A given lane sends its pairs in the same order as before.

## When the result becomes visible

Let s be a regular visit whose projection is read by the third layer in the same kernel. The last four additions issue at step zero of visit s + 1 in the fourth layer. Group one reaches barrier 15 at the end of that visit. Group two waits on that barrier at the start of s + 2. Group two then reaches barrier 9 at step 15 and group zero waits on it at step 14 of s + 2. Group zero participates with all four warps. Thus the group zero release at step 10 of s + 3 follows the additions from all three groups.

The regular third layer waits for the full count for visit s + 3 at step 14 of s + 4. The reader packs the result at step 3 of s + 5. The same slot is used again at s + 8. The final five visits do not require a reader in the running kernel. I keep the normal tail path after the kernel. No transfer or release moved.

The cost is a longer register lifetime and a conditional branch. In the first builds with the original resident bias counts the two and four pair versions spilled 8 and 20 bytes respectively. I discarded both. The reduced counts can cost extra shared reads. The two comparisons here cannot isolate the effect of those reads from the schedule.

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
| [2789](https://github.com/Layr-Labs/tpow.fast/pull/2789) | 0x471 | 1309.814 | 1309.951 | 1420.74 | 365.31 | 0.4847 |
| [1084](https://github.com/Layr-Labs/tpow.fast/pull/1084) | 0x471 | 1303.127 | 1302.290 | 1413.65 | 366.95 | 0.4804 |
| [1872](https://github.com/Layr-Labs/tpow.fast/pull/1872) | dadon | 1312.114 | 1311.675 | 1410.81 | 365.68 | 0.2821 |

## Verification

Both final builds change one of 69 CUDA 13 device bodies from PR 2527. The four pair build uses 168 registers and 4608 instruction slots. In that body the five matrix instructions end at index 2575. The four previous additions occupy 2578 through 2581 and the turn is at 2589. The alternative with two pairs uses 165 registers and 4600 slots. Matrix instruction, warp group wait, stage synchronization, CTA barrier and transfer instruction counts match the original square. Both builds have zero spill stores and loads in CUDA 13. All 68 CUDA 12 device bodies match the control.

I extracted the carry, issue, address and terminal code from the device preprocessing output for host tests. I checked 1293792 visits and 10350336 paired additions per build. The test compares every value and destination with an independent calculation. I also checked 196608 aligned addresses across both page parities, 10001 lengths for the credit schedule including the final visits, and 24 mutations per build. All mutations were caught. Optimized and sanitized host tests agreed. The tests check schedules, values and addresses. GPU synchronization and any time saving need the official run.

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
