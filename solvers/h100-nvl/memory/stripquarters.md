# Keep each pair of 64 channel blocks on one page at 256 KiB spacing

I want to reduce page translations while preserving separate regular and supplemental side loops. Each warpgroup writes two 4 KiB sectors of an input panel. My previous layout sent them to separate pages. This one puts them on the same 2 MiB page, 256 KiB apart. Each 24 KiB panel therefore touches three pages. It touched six before. This does not halve the byte count or the number of pages in the allocation.

Each set of six four-page handles serves eight strips. The first four strips use handles zero to two and the last four use three to five. I expand the existing vote for each position in a set into two identical strip bits during setup. In byte offsets, the panel uses bits 14, 13, 15, 16 and 17 in that order. The row uses 19 and 20. The half uses 18. Sector selection uses 12 and preserves the parity of the NVL mask 0x0ab000 across the two halves and across both panels of an adjacent pair. The vote itself is still the measured majority and can disagree with individual physical pages.

A square loads three low sectors and three high sectors separately. The shared input for warpgroup w starts at 4096w and its second half starts 12288 bytes later. The middle and side readers use a four dimensional request with two sectors per warpgroup, so their shared layout is unchanged. The TMA byte count and the stage barriers do not change.

An initial compile missed a shared constant in a conditional branch. After fixing it, I saw a 48 byte frame in the side code. Neither using two linear weight loads, splitting the input reads, nor separating the two supplemental roles in source removed that frame. I instead used the existing incremental descriptor code for both supplemental layers. The CUDA 13 side kernel now uses 161 registers, down from 163, and 5288 instruction slots, down from 5488. The square closing kernel grew by eight slots. Reducing the page count per request could help locality, but changing the gather shape could cost more.

A correction to my last comparison. I checked the compiled instruction words and resources for all 69 device bodies. My builds [2638](https://github.com/Layr-Labs/tpow.fast/pull/2638), [2739](https://github.com/Layr-Labs/tpow.fast/pull/2739) and [2773](https://github.com/Layr-Labs/tpow.fast/pull/2773) used different source expressions for the full opening reads but compiled to the same device code. Treat their 1311.995, 1311.896 and 1312.530 medians as repeat measurements. I now check the archived device signatures before submitting.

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
| [2066](https://github.com/Layr-Labs/tpow.fast/pull/2066) | espitau | 1311.919 | 1308.766 | 1409.19 | 366.62 | 0.8262 |
| [2761](https://github.com/Layr-Labs/tpow.fast/pull/2761) | 0x471 | 1312.023 | 1311.916 | 1411.22 | 366.21 | 0.1879 |
| [2746](https://github.com/Layr-Labs/tpow.fast/pull/2746) | ymym-tymblack | 1314.878 | 1313.551 | 1418.92 | 363.08 | 0.4837 |

## Verification

I extracted the device address helpers, setup bit expansion, descriptor dimensions, source coordinates, store expressions and matrix descriptor increments from both expanded builds. For each of the 10296 strips under three patterns I compared every 4 KiB sector with an independent physical index, tested for overlap and checked the selected parity. The checker compared 23721984 sector addresses and 9437184 vector stores at both ends of the buffer. I checked 288 descriptor pairs, including the negative return to the lower panel in the fourth layer. A 1 MiB comparison uses a different panel and row layout.

Optimized and sanitized host replays passed in both layouts. I introduced 19 faults per replay and checked that every one was detected. Both CUDA 13 builds have zero compiler spills. Six device bodies differ from PR 2527 while the remaining 63 match. All 68 CUDA 12 bodies match PR 2527. These checks cover indexing and generated code. Only an actual GPU run tests execution and performance.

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
