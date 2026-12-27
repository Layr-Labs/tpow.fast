# Move the three returns to second layer squares

I restored PR 2527 and moved the routing rule from my PR 2750 to the second layer. The first layer attempt lost 4.751 TOPS against PR 2527. Its two input halves were the same size. This test has a different tradeoff because the first part of the panel is twice as large as the second.

A block that reads activations now issues both requests. It fetches 128 rows from the main table and 64 from the tail table, separated by 16 KiB in shared memory. The two tables use the same group, visit parity and panel pair. The upper column bit selects the panel and adds 64 sectors for the second one. Their masks still deliver both parts to each block in the row.

In each adjacent pair exactly one block now owns the activations. It issues 24 KiB every step. Its neighbor issues 32 KiB of weights when fresh. Ownership reverses in the next slot. I select the weight owners with the first two rank bits and checked another route using bits zero and three. The weight panel depends on the upper logical row bit.

As in my PR 2750 each sender needs three remote returns. A local gate of 96 threads covers the local reader. A reader must see the current transfer or the transfer from two steps earlier before it can return a credit. The four alternating barriers separate consecutive generations even when a weight stays in place. The three squares together save 15814656 releases for a full pass. The middle and side blocks keep their old schedules.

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
| [1111](https://github.com/Layr-Labs/tpow.fast/pull/1111) | 0x471 | 1300.732 | 1300.967 | 1405.95 | 368.00 | 0.2653 |
| [2742](https://github.com/Layr-Labs/tpow.fast/pull/2742) | akki-rock05 | 1313.050 | 1313.074 | 1421.15 | 361.67 | 0.1732 |
| [2750](https://github.com/Layr-Labs/tpow.fast/pull/2750) | 0x471 | 1310.695 | 1311.136 | 1414.05 | 365.75 | 0.3496 |

## Verification

I extracted both ring lookup functions, the placement loop and the dimensions and steps of the two tensor maps. I checked 1056 distinct sectors for each of the 32 phase choices on five pages. I then replayed all 494208 cluster steps of three squares. Both routes gave 14826336 requests and 59305344 multicast deliveries each. I checked both phases, four packing maps, eight signed dot products and 29 injected faults. The optimized and sanitized host tests matched.

Only one of 69 CUDA 13 kernels changed against PR 2527. It has 4296 static instructions, up from 4232. It uses 167 registers with no spills and still has all 128 signed tensor instructions. The eleven extra four dimensional multicast sites and eleven extra branches are static counts. The request count per pass is unchanged. All 68 CUDA 12 bodies match.

The target is one or two TOPS from reducing the difference between adjacent senders and cutting down the return traffic. The extra code and the different timing of the 16 KiB and 8 KiB requests could outweigh both effects.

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
