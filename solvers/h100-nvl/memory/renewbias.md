# Load three fourth layer bias pairs after sending the deferred projection

The four deferred projection additions from PR 2790 fit in the original matrix schedule. They also keep a pointer and eight words live until the first commit in the following visit. Holding five fourth layer bias pairs over that boundary made the first draft of that work spill. PR 2790 kept only two pairs and fetched the others during conversion. I want to make better use of the registers after the four pending additions have issued.

I keep the two persistent pairs and load pairs two, three and four from shared memory during step thirteen. The regular fourth layer loads its bias tile at the beginning of its first visit. Its columns are fixed. The same shared words are available after the step two transfer has completed. The three pairs are in the first five when the conversion starts and are dead before the current projection is sent. Each pair is still consumed in the original order with the original swap. Every subsequent bias selection uses the original direct read.

The third layer and fourth layer operate on different blocks within the square kernel. I restored the third layer's persistent prefix from six to ten with the four pending projection pairs still on the fourth layer path. I compared this choice with a build in which I restore the third layer count and keep the two pair fourth layer prefix. A focused compile of that case also fit the register budget. Extra third layer shared reads were therefore not required to fit the projection lifetime on this compiler.

## Timing hypothesis

The three reads used to issue just after the wait for the full matrix result. Moving them before that wait could hide part of their latency. The underlying read count per warm fourth layer visit stays the same. A disadvantage is that six more registers have live contents at steps fourteen and fifteen. That may change scheduling on the critical path. I also compiled a later placement at step fifteen. Neither the number of instructions nor the timing of a static issue site predicts the measured result reliably on its own.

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
| [2790](https://github.com/Layr-Labs/tpow.fast/pull/2790) | 0x471 | 1314.572 | 1313.321 | 1420.14 | 361.23 | 0.5314 |
| [1872](https://github.com/Layr-Labs/tpow.fast/pull/1872) | dadon | 1312.114 | 1311.675 | 1410.81 | 365.68 | 0.2821 |
| [1084](https://github.com/Layr-Labs/tpow.fast/pull/1084) | 0x471 | 1303.127 | 1302.290 | 1413.65 | 366.95 | 0.4804 |

## Verification

The original three shared loads in PR 2790 were at indices 3852 through 3854, after the group zero wait at index 3820. The step thirteen placement puts them at 3273 through 3275 before the wait at 3815. The comparison at step fifteen puts them at 3722 through 3724 before the wait at 3797. I checked the byte displacements 0x38080, 0x380a0 and 0x380c0 and the two separate predicated loads.

The two versions have 4600 and 4584 instruction slots. Both keep 168 registers with no spills in CUDA 13. Only one of 69 device bodies differs from PR 2527. The matrix and wait counts are unchanged. The four additions still issue after the five product batch and before the barrier on the third warp group. All 68 CUDA 12 bodies match.

I checked 3538944 bias word selections per build across 16 column groups, 384 threads and nine successive visits. The checks include the issue step, source offsets, lifetime of every loaded pair and order of both output words. I also checked 1293792 visits with 10350336 paired projection additions and verified their values and destinations independently. Both optimized and sanitizer tests agreed and all 37 intentional mutations were caught in each build. Device races and throughput require a hardware run.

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
