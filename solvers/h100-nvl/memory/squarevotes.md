# Return three receipts per first layer block

I kept two 12 KiB transfers per input panel and two 16 KiB transfers per weight panel from my PR 2527. I assign one operand to each of the sixteen blocks of a first layer square. On a fresh step two adjacent blocks together issue 56 KiB before the occasional bias. One owns two input halves and the other owns two weight halves. My PR 1111 used a fixed assignment with different panel sizes per request.

For slot zero I give the weights to ranks whose two low bits agree. For slot one I reverse that choice. Logical rows and columns still each have two owners of the required operand. Their high logical bit selects the panel while the masks, packing, global origins and destination bytes stay fixed. I also compiled a variant using physical bits zero and three.

PR 2742 by akki-rock05 omitted a release to the local block in three layers. I kept the 96 thread local gate. Warp zero joins the first warp of each of the other two groups before it can issue a later transfer into that slot. I send three remote receipts to the other owners and set every first layer empty barrier count to three. A complete four square pass has 31629312 such receipts, down by 21086208. The second layer keeps its own routing.

A weight owner skips its multicast on the first two steps after the initial visit. The return still goes to that owner. It waits on alternating empty barriers even on the retained steps. A reader finishing step t must have received the owner's transfer at t or at t minus two. Either one follows the wait for the receipts from t minus four. This is why a later receipt cannot enter an earlier generation of the same barrier.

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

## Verification

Both routes passed 658944 cluster steps per candidate with 19768448 input and weight requests and 79073792 deliveries. I also checked both return phases, four packing maps, eight signed dot products and 26 injected faults. Optimized and sanitized host replays agreed.

The regular opening kernel uses 167 registers, one more than in PR 2527. The static instruction count rose from 4232 to 4296 with seven extra multicast sites and seven extra branches. It keeps all 128 signed tensor instructions and has no spills. The other 68 CUDA 13 bodies and all 68 CUDA 12 bodies match PR 2527.

The extra paths may reduce the benefit. The aim is to save enough synchronization time and energy for a gain of one to three TOPS. Only the GPU can establish the effect.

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
