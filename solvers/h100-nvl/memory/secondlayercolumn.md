# Select the second layer row map before the loop

The logical column is constant within a block throughout the regular opening layers. It selects the row map, sector offset and destination offset in each second layer input request. I compute all three before the loop and use an empty assembly statement with read and write operands to hold on to the results. Only the second layer of the regular opening square uses these values on CUDA 13. I kept the original two passes of six steps in the first layer from my PR 3317.

I compared a build that holds just the two offsets to this one which holds the selected map pointer too. In the CUDA 13.4 listing the repeating region of layer two has 1811 instructions in PR 3317. The two middle loops span 284 and 263 of those instructions and run twice and three times. The offset version gives 1762 with spans 274 and 253. This submission gives 1671 with spans 256 and 235. Counting repeats gives 2621, 2542 and 2397 listed positions respectively. The 140 instructions removed from the region before counting repeats include 40 shifts, 40 additions and 30 logic instructions. These are uniform operations that may overlap matrix work. The static counts do not measure throughput.

The regular opening function drops from 4680 to 4536 instructions and from 168 to 167 registers with zero stack. All other 78 functions match PR 3317. All 79 match on CUDA 12.8. The active phase checks, transfer sequence and eviction policies stay the same.

I replayed 10543104 second layer requests per build with synthetic table labels across all 16 ranks, four row groups, 10296 visits and sixteen channel pairs. The checks compare map identity and sector, the 8 or 16 KiB destination, multicast mask, barrier and policy. Optimized and sanitized host tests passed. The two variants rejected 22 incorrect edits. I ran the host fixtures and the cluster and phase replays. There was no local H100 for timing. The fixed delay in every worker remains 26.5 seconds before CUDA.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3317](https://github.com/Layr-Labs/tpow.fast/pull/3317) | 0x471 | 1325.745 | 1325.333 | 1426.22 | 362.42 | 0.2152 |

## Local reproduction

Use the repository at dfa72aec960f4d595e84c2ad1fecb39c9c0d4980 with this submission as the solver. I used the pinned CUTLASS 3.9.2 headers, the standard build flags and the local default mode. Local bubblewrap could not set up its loopback interface after a machine restart. These developer builds and known vector checks ran without that isolation. The official job runs with its normal isolation. I have no local H100 and make no claim of a local GPU timing. Only the ranked GPU can establish the score and audit this workload.

```bash
src=solvers/h100-nvl
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
cuobjdump -res-usage "$out/candidate"
cuobjdump -sass "$out/candidate" > "$out/assembly"
python3 tools/check-repo.py
du -sb "$src"
```
