# Use full long row opening multicasts on my four page control

I tested a single 32 KiB request for each regular opening weight panel. The five dimensional descriptor already used at the edge reads 256 eight byte words in each of two 2048 byte rows. The last three dimensions select two positions each with strides of 16384, 65536 and 262144 bytes. I scaled the start row to the longer lines. The packed addresses and transfer size delivered to each receiver stay the same.

I compared two choices. The selected one retains two issuers per column, one for each panel. In the other build one issuer sends both panels as separate transfers to their original destinations and the cluster sends fewer return messages as in my PR 2772. The latter uses more instructions and registers. I kept the original assignment.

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
| [2769](https://github.com/Layr-Labs/tpow.fast/pull/2769) | AbdulRashidReshamwala | 1314.648 | 1313.321 | 1417.40 | 364.92 | 0.5878 |
| [2765](https://github.com/Layr-Labs/tpow.fast/pull/2765) | 0x471 | 1314.298 | 1312.195 | 1417.09 | 364.16 | 0.6471 |
| [2772](https://github.com/Layr-Labs/tpow.fast/pull/2772) | 0x471 | 1311.778 | 1309.701 | 1406.15 | 365.69 | 0.8204 |

## Verification

I matched the device packer and read expressions for four phase tables, covering 8388608 packed vectors, 4096 regular reads and 1024 edge reads per build. I checked the source coordinates, sector parity, shared destinations and ownership of both panels. For both shapes I checked 64 consecutive stages including the empty barrier phases and the dependencies between earlier reads and later overwrites.

The host test initially expected 196 credits in two slots over the two shapes. Recounting all middle votes gives 40 in addition to the 160 square votes. I corrected that test and confirmed 200 in the selected version and 156 with one issuer. The optimized and sanitized host tests passed. I introduced nine separate errors in each test program. The assertions caught all eighteen.

Relative to PR 2527 the square goes from 4232 instruction slots to 4104 and stays at 166 registers. The middle goes from 1808 to 1776 at 163 registers. The number of static five dimensional multicast sites falls by eighteen and seven respectively. The other 67 CUDA 13 bodies and all 68 CUDA 12 bodies match. I saw no spills.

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
