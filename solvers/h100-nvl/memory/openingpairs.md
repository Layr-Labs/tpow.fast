# Read adjacent opening panel pairs with a two dimensional map

I wanted to keep each pair of successive opening weight panels together on every page while reading each full panel with one transfer. My PR 2743 had eight planes contributing 4096 bytes each and needed a third coordinate. Here I use one map for the regular and side requests and read sixteen rows of 2048 bytes on sixteen pages. The two panels in a pair occupy adjacent sectors in each row. This is separate from changing the order of the products.

I searched all 1024 strides in units of 2048 bytes. I took the sixteen multiples of each stride starting at zero modulo 1024. Eight strides give distinct positions with even parity on bits 1, 2, 4, 6 and 8. The only one of those that preserves the pair index in the high four bits is 68. Multiplying by 68 makes two copies of that index in bits two through five and six through nine. In each copy the first and third bits land on parity taps. I apply the column by XOR in the lower copy, use bit one to account for the column, layer and page choice, and select the panel in the pair by bit zero. This parity is a routing hypothesis.

The alternative uses the overlapping shifts from my PR 2764 with the new opening path. In the main square it uses 4040 instruction slots against 4048 with stride 68 and 4232 in PR 2527. I chose 68 because its low bit keeps each pair adjacent. In both versions I count eighteen full two dimensional multicast load instructions in place of thirty six five dimensional halves in that kernel. This is a static count and the delivered bytes are unchanged.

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
| [2739](https://github.com/Layr-Labs/tpow.fast/pull/2739) | 0x471 | 1311.896 | 1311.887 | 1413.65 | 362.68 | 0.3353 |
| [2743](https://github.com/Layr-Labs/tpow.fast/pull/2743) | 0x471 | 1313.175 | 1313.237 | 1413.04 | 364.91 | 0.2513 |
| [2764](https://github.com/Layr-Labs/tpow.fast/pull/2764) | 0x471 | 1304.294 | 1304.368 | 1406.15 | 365.41 | 0.4453 |

## Verification

Both builds keep 166 registers in the regular square and 168 in the side path. I checked the signed products and barriers. There are no spills. Against PR 2527 the pack, square, rectangle and side kernels change. The other 65 CUDA 13 bodies and all 68 CUDA 12 bodies match.

I extracted the active pack and load arithmetic from each device expansion. An independent host model checked inverse recovery, 12582912 vector writes and reads per build, 6144 transfers, 61440 injected address faults, 132478 page choices and simulated cleanup after 110 failed setups. In all seven successful simulated setups the descriptor points into the final mapping. I ran optimized builds, address sanitizer and undefined behavior sanitizer.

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
