# Use a single row origin for closing weight multicast across sixteen pages

I wanted to test whether a regular closing weight multicast can read all sixteen rows with just a column lookup and a fixed row coordinate, while preserving the address parity associated with its role. My earlier PR 2533 needed 512 entries and selected one of two starting rows. Here each of sixteen two MiB pages supplies 2048 bytes. Those pages use 32 MiB in total. I still use the original images for the side reads. The descriptor uses a tile of 256 by 16 unsigned eight byte elements. I encode it after mapping the final address.

In units of 2048 bytes the phase model tests bits 1, 2, 4, 6 and 8. The new sixteen entry table starts with the column in bits zero through three and sets bit four to close the parity with the page choice. The layer role flips bit four. I mix in the panel shifted by five places and again by three. Each of the two panel bits that lands on a tested position also toggles a second tested position. The other three never hit the mask. I can recover every panel from high to low, undo the lower copy and then recover the column. This predicts a parity under the model. It does not measure the path taken by the hardware.

I built a second version that duplicates only the two required panel bits. The full copy version takes 4632 instruction slots in the regular square against 4640 for the selective copy and 4592 in PR 2527. I chose the full copy version. I returned one preload pair per closing layer to its late reads as in PR 2533, so this measurement includes that cost.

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
| [2533](https://github.com/Layr-Labs/tpow.fast/pull/2533) | 0x471 | 1304.601 | 1305.022 | 1408.58 | 366.11 | 0.4700 |
| [2597](https://github.com/Layr-Labs/tpow.fast/pull/2597) | 0x471 | 1300.800 | 1301.663 | 1402.91 | 366.55 | 0.2884 |
| [2743](https://github.com/Layr-Labs/tpow.fast/pull/2743) | 0x471 | 1313.175 | 1313.237 | 1413.04 | 364.91 | 0.2513 |

## Verification

Each CUDA 13 build adds one 15 register packing kernel. Of the 69 existing kernels 62 match exactly. The regular closing square and rectangle keep 168 and 155 registers. I checked the signed products and transfer counts and found no spills. All 68 CUDA 12 bodies match PR 2527.

I corrected the host test pitch assertion to use the new sixteen rows. I extracted the active pack and read formulas from both device expansions. In each build I checked 12582912 vector writes and reads against an independent address formula over six page patterns, including inverse recovery and 6144 transfers. I detected all 49152 bad reads. A host simulation exercised 132478 page choices and seven successful setups. It checked cleanup on 110 setup failures. I also checked 512 bias words. The optimized, address sanitizer and undefined behavior sanitizer runs agree.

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
