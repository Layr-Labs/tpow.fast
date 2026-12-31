# Balance weight suppliers in each pair of the eight-block clusters

I started with the fourteen implementation files of my PR 3275. I changed only the rank order, inverse and two destination masks of the 4 by 2 clusters. At physical ranks zero through seven the logical ranks are now 0, 2, 1, 3, 4, 6, 5 and 7. Only the bottom three bits of each block index change. The inverse sends each remote return to the physical block that supplied its input. The two ranks in each pair now represent the same column and weight panel but opposite slot ownership. In the alternate path the fixed producers now also divide evenly, one per pair.

I enumerated all 40320 assignments. For an ordinary full step, each block supplies 24 KiB of activations and four of the eight also supply 32 KiB of weights. A pair requested up to 112 KiB in PR 3230. Here every pair requests 80 KiB on either phase. I counted traffic across consecutive groups of two and four ranks once per receiving group and independently once per receiving block. For each of these estimates I checked the calculation from both the sender and the receiver side. The selected mapping preserves the crossing estimates of PR 3230. In PR 3275 weight and activation data spread to more groups. The model omits retained steps and does not establish how the chip routes traffic.

Both toolkit comparisons start at PR 3275. Only three of the 79 CUDA 13 functions change. In the alternate opening, online opening and closing paths I counted 1480, 1960 and 2152 instructions. Each keeps its register count and uses zero stack. I checked every changed assembly line against the four new constants and one uniform register assignment at setup in each function. All CUDA 12.8 functions match. Optimized and sanitized host tests checked 65536 lookups including high block indices, 128 data deliveries, 80 remote returns and 32 slot counts per mapping. Both host fixtures and the activation, weight, prefetch and distance checks passed. The original upper panel phase observation, single writers and constant 26.5 second wait in every worker are intact. No local H100 was available for timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3271](https://github.com/Layr-Labs/tpow.fast/pull/3271) | vuongDang | 1325.131 | 1324.993 | 1427.03 | 362.69 | 0.2871 |
| [3275](https://github.com/Layr-Labs/tpow.fast/pull/3275) | 0x471 | 1324.898 | 1324.472 | 1426.62 | 362.70 | 0.1733 |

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
