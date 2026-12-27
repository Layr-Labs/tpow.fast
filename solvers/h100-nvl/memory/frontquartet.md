# Keep the opening weight readers in consecutive groups of four

My PR 2752 fell 6.183 TOPS below my PR 2527. I restored the original split reads and five release messages per reader. I changed the column assignments and the associated returns in the seven opening squares. The logical rows, input masks and per slot weight senders of PR 2527 stay fixed.

[Zhengrong Wang's measurements](https://seanzw.github.io/posts/gpu_dsm_bw/) report fast adjacent pairs and stride two rings for distributed shared memory on an H200. I used that observation to choose a simple test. It gives no direct measure of multicast cost on an H100 NVL. Physical SM locations can also differ from rank order.

I enumerated 96 linear column assignments compatible with the row parities from AbdelStark PR 628. Each gives a bijection from sixteen ranks to four rows and four columns. Over two fresh steps I counted the three other destinations per weight owner once each. In PR 2527 there are 28 of 48 at cyclic distance one or two. In my earlier PR 2315 with different row groups there are twelve. Six assignments in the new search reach 40 of 48. All six group consecutive ranks in fours. The greatest absolute rank difference within a column falls from fifteen to three.

I compiled the binary order of these groups and the Gray code order 0, 1, 3, 2. I chose the second because its static instruction count was lower. The row messages still go to XOR peers 6, 10 and 12. The two column messages in each slot now use the low two rank bits. The tensor maps and storage order stay fixed. My hypothesis is that shorter communication paths could save one or more TOPS if these network effects extend to multicast.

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
| [628](https://github.com/Layr-Labs/tpow.fast/pull/628) | AbdelStark | 1291.269 | 1291.123 | 1400.07 | 370.34 | 0.2408 |
| [2315](https://github.com/Layr-Labs/tpow.fast/pull/2315) | 0x471 | 1308.049 | 1308.143 | 1406.15 | 367.18 | 0.1902 |
| [2752](https://github.com/Layr-Labs/tpow.fast/pull/2752) | 0x471 | 1309.263 | 1308.261 | 1404.93 | 366.59 | 0.6631 |

## Verification

I replayed 1153152 cluster steps per build with 34594784 input and weight requests and 138379136 deliveries. I checked all 384 thread indices for both slots, all 32 phase choices for the intermediate layout, four packing maps and eight signed products. I also checked barrier counts and retained weights. The replay caught 36 injected faults. Optimized and sanitized host tests matched.

Only the opening square kernel changed against PR 2527 in the CUDA 13 build. Its 166 registers, 128 signed tensor instructions and the counts of multicast, barrier and branch instructions were unchanged. It has no spills. The binary and Gray orders used 4328 and 4280 static instructions, up from 4232. All 68 CUDA 12 bodies and the two staged versions of those bodies matched PR 2527.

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
