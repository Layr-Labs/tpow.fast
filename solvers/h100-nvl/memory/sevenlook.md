# Group third-layer input prefetches into two bursts with the middle cluster

Each regular third layer strip visits sixteen K steps. The three square clusters use the same activation rows. They consume the rows with different weights. Thus a prefetch by one cluster can help the demand requests from the others if the input stays in L2. My aim is to gather the requests into fewer groups, giving the memory system a longer interval between groups.

## Seven future steps

At step zero or eight each square takes responsibility for two future steps. The first takes distances one and five, the second takes two and six, and the third takes three and seven. The middle cluster takes distance four. For one future step the sixteen blocks of a square request 12 KiB each. The eight middle blocks each request 24 KiB. Either arrangement covers all 48 sectors of 4 KiB in one step. The two groups together send 208 prefetch instructions for 2.625 MiB of unique addresses per strip. The original demand requests still cover all sixteen steps.

I also compiled a four step schedule with distances one through three on the squares and no middle prefetch. It issues 192 prefetches for 2.25 MiB per strip. The four step concept and the three short distances come from PR 2794. Unlike its prefetch helper I reuse the policy of the current request. The squares use evict unchanged and the middle uses evict first.

## Address calculation

The tensor coordinate is a line number in units of 128 bytes. On a group boundary, stepping one, two or three pairs changes the line by XOR with 0x60, 0x120 or 0x140. These adjustments include the parity bit. The fourth pair toggles 0x200, which does not participate in that parity. Its XOR with each earlier adjustment gives the final three offsets. The alternating order uses the same deltas because the change of order itself is XOR with fourteen. I select the short distance with bits two and three of the column index. The home group, CTA row, half panel and probed parity stay fixed.

All hints use already populated third layer inputs from the completed opening phase. I leave the actual loads, barriers, waits and release counts intact. More outstanding requests can displace useful weights, and these prefetches may arrive too early or too late. The longer schedule also adds instructions in the middle kernel. No initialization behavior changed.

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
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |

## Verification

I extracted the routing functions, tensor coordinates, transfer decisions and prefetch expressions from the device preprocessing output for each version. The host model checks 10296 strips under both possible page parities, all 16 steps and all 56 regular third layer blocks. It independently derives each sector, rejects duplicate requests, checks the allocation bounds and requires exact coverage. Both optimized and sanitizer tests passed. I detected 25 deliberate errors for the short schedule and 30 for the long one.

The eight step build changes two of 69 CUDA 13 kernels. The square has six static UTMAPF.L2.3D sites and the middle has three. These are instruction sites in partially unrolled loops. The square uses 168 registers and 4624 slots. The middle uses 155 and 2248. The four step build changes only the square, with four prefetch sites and 4616 slots. There are no spills. The counts of matrix operations, demand transfers, barriers and waits match the control. All 68 CUDA 12 device bodies also match. These tests establish the requested coordinates and compiled instructions. They do not measure physical HBM bursts or a speed gain.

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
