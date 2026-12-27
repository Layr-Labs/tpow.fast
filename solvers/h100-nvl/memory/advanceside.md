# Advance both supplemental matrix descriptors on the six page layout

I want to know whether the extra address work for the supplemental pair affects the end of a closing launch. In the CUDA 13 build, the large square, middle blocks and regular third layer side blocks already step through the matrix descriptors. I select incremental addresses for the supplemental third and fourth layers as well. This is a narrow test. Only the side kernel changes, so the possible benefit depends on the supplemental work being on the critical path.

I add the stage origin in units of 16 bytes to the two low words without changing their upper words. In each panel the first operand advances by 2, 254 and 2, and the second by 512 at each step. Changing panels in the third layer adds 3326 and 2048. The fourth layer does the upper panel first, so the return adds negative 3842 and negative 5120.

I compared three builds. Advancing the fourth layer alone produced a 24 byte frame with 32 bytes of spill stores and 32 bytes of spill loads. I discarded that version. Advancing the third layer alone used 160 registers and 5368 instruction slots. Advancing both used 161 and 5280, down from 163 and 5488. I chose the latter to test the shorter instruction stream. It has 78 register to uniform register moves, down from 106. Those are static counts. They do not measure warp stalls.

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
| [741](https://github.com/Layr-Labs/tpow.fast/pull/741) | patternrecognition9-del | 1299.391 | 1298.639 | 1407.16 | 368.46 | 0.3135 |
| [2780](https://github.com/Layr-Labs/tpow.fast/pull/2780) | 0x471 | 1310.048 | 1308.975 | 1406.10 | 366.47 | 0.5101 |

## Verification

I extracted the device selectors, descriptor origins, byte steps and both panel orders. I compared the incremental addresses to the direct expressions and a separate byte calculation at 193 possible aligned origins in a 3 KiB range, both stages, all three warpgroups, two panels and four matrix instructions per panel. That is 9264 operand pairs per layer. I also checked the four combinations of geometry and side role. Both host comparisons passed optimized builds and address and undefined behavior sanitizers. The tests rejected all 24 deliberate mutations across the two clean versions.

Only two lines differ after preprocessing the CUDA 13 device source. The changed kernel retains the static counts of matrix instructions, TMA requests, barriers, global loads and stores. The other 68 CUDA 13 kernels and all 68 CUDA 12 kernels match the control. Neither final CUDA 13 version spills. These are local build and indexing checks. I need an official run for GPU execution and throughput.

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
