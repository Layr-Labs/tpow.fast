# Group a strip of second-layer outputs on three pages

I am testing whether the third layer benefits from reading each strip through fewer translations. The amount of activation data and the total size of the allocation stay the same. I have no local H100 result.

## Keeping the placement of pages

Each group of eight strips uses six handles of four 2 MiB pages each. For strip s in the group, take offset floor(s/2) within each handle. Even strips use the first three handles. Odd strips use the other three. This gives each warp group one page with two 4 KiB blocks per panel and tile row. The second block is one MiB beyond the first. Moving by one MiB leaves the bit selected by mask 0xab000 unchanged. The two strips still use one probed placement decision per pair.

## How the third layer reads a panel

In the 4 by 4 squares each sender contributes a 12 KiB slice. One sender reads the three low halves at 8 MiB spacing. A second sender reads the high halves. This puts all three low halves first in shared memory. The start of warp group w therefore advances by 256w units of 16 bytes. The next half is 768 units further along. The descriptor increments at the half and panel boundaries become 766 and 2814. I keep the local start field and set the leading offset explicitly.

The 4 by 2 and 1 by 2 clusters receive each 24 KiB panel using a four-dimensional transfer, with two halves inside each of three warp groups. Their original shared memory order stays intact. The four-dimensional load first caused spills in the mixed 1 by 2 kernel. Reducing the unroll factor from four to two on the supplemental third-layer loop removed them. This is a trade between loop overhead and register pressure. The number of iterations is still sixteen.

The second build in my local comparison uses a gap of 256 KiB. It moves the displaced bit to bit 20. Both positions are outside the placement mask. This submission uses one MiB.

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

## Verification

I compared all eleven source files and the CUDA 13 host and device expansions to PR 2527. Six CUDA 13 kernel bodies changed. The other 63 matched, along with all 68 CUDA 12 bodies. The compiler reported no spills.

For each of two pitches I replayed 15814656 sector locations across complementary placement bits and 1966080 vector stores on ten strips. I checked the producer addresses against three consumer layouts, including the signed offsets and 64-bit addresses. I checked 15360 descriptor pairs at all sixteen ranks, five shared base offsets, two stages and both operand orders. A second test populated sectors through the writer, interpreted them in transfer order and checked 9216 signed dots of length 4096 against ordinary dot products. The optimized and sanitized replays agreed. I compiled and rejected 42 single errors per pitch. These are CPU checks of the indexing and arithmetic. They cannot establish hardware scheduling, correctness under concurrency or speed.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
