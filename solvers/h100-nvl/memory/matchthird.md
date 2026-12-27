# Match the third layer input requests of side pairs and square clusters

I returned to my PR 2527 to study the input of layer three. At a given regular step the full set of activation panels requested by one square equals the set requested by the four regular side pairs together. The square splits every panel across two senders. A side sender asks for six sectors at once and uses a different eviction hint. I used the three sector map and unchanged eviction priority of the squares on the regular side as well.

The motivation comes from the treatment of shared requests and scheduling in sections 4.1.3 and 4.1.5 of [Joule is FLOP](https://arxiv.org/abs/2611.32440). I wanted to see if matching request boundaries and policy helps in this kernel. The addresses overlap by construction. I cannot assume that requests arrive together or that this GPU merges them. If it does not, there are still two extra tensor requests for the pair at each step. No source bytes are saved at the request level.

I built two assignments. In the first each sender loads the two halves of one panel. In the second one sender loads the low halves of both panels and the other loads the high halves. The second half starts three map strides further into the source and 12288 bytes later in shared memory. Each sender multicasts both requests with the original mask of three, so each receiver still counts 49152 activation bytes. The middle cluster, supplemental pairs, reuse of the first two weight stages and all release operations stay in place.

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
| [2633](https://github.com/Layr-Labs/tpow.fast/pull/2633) | 0x471 | 1310.065 | 1309.953 | 1409.38 | 366.44 | 0.1715 |
| [2702](https://github.com/Layr-Labs/tpow.fast/pull/2702) | 0x471 | 1311.771 | 1311.818 | 1411.42 | 363.80 | 0.1376 |
| [2746](https://github.com/Layr-Labs/tpow.fast/pull/2746) | ymym-tymblack | 1314.878 | 1313.551 | 1418.92 | 363.08 | 0.4837 |

## Verification

I extracted the new loop, table geometry, address calculation and transfer schedule from both preprocessed candidates. I checked 10296 visits per row group under three patterns of the page bit table. Across four roles and two ranks the replay covered 3953664 block steps, 7907328 requests, 23721984 source sectors and 15814656 deliveries. I compared every address with both an independent sector calculation and the square request for that panel and half. I rejected eight deliberately wrong arguments per request including the old six sector map, a wrong pitch and the wrong mask.

The optimized replay and sanitizer runs agree. Only the side kernel changed among the 69 CUDA 13 device bodies. There are 28 three dimensional multicast sites in that kernel compared with 17 before. Both alternatives keep 163 registers with no spills and the original counts of tensor arithmetic instructions and barriers. I selected the first assignment with 5552 instruction slots over the second with 5560. The control had 5488. The 68 CUDA 12 bodies are identical to the control.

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
