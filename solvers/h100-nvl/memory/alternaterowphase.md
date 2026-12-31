# Alternate the row phase within each pair of the regular squares

I started at my PR 3230. Only tpow_solver.cu changes. On each regular four by four cluster, an even physical rank keeps its row. An odd physical rank takes the row that previously belonged to that rank XOR 14. This flips the upper bit of the row on each odd rank. It preserves the low bit that selects the weight panel. The assignment is its own inverse. The column of every rank stays fixed in the two regular kernels, as do the masks for activation and weight delivery. I applied the inverse to the remote reply addresses and the lane selectors for the special projection votes.

This separates a change in request balance from a change in column placement. In PR 3094 I balanced each pair but split the weight recipients between four pairs per column. That lost 5.701 TOPS on the median against PR 3053. Here each column still occupies two pairs. On an ordinary step with both inputs requested, there is now one weight issuer in each pair on either slot. The busiest pair requests 56 KiB in layer one and 64 KiB in layer two instead of 88 and 96. The total remains 448 KiB across the cluster for each layer. These counts omit retained steps. They describe requests and do not assume any particular physical scheduling of adjacent ranks.

I checked the active tables and the compiled instructions with CUDA 13.4 and 12.8. Each toolkit changes only two of 79 device functions. The opening kernel changes 25 immediate operands and the closing kernel 23. I rebuilt each instruction stream using the changed positions and checked its digest. All other instruction bits match. In the 2888 byte constant section I verified the offsets and contents of 96 bytes of rank tables. Only the two projection vote tables differ. Every CUDA 13 device function has zero stack.

I checked both slots, all 160 ordinary remote returns and the special projection lanes. The route test rejected 256 damaged tables. The host fixtures, weight, activation, prefetch and distance checks passed. I kept the original single writers and the phase observation of PR 3230. The wait in every worker stays fixed at 26.5 seconds before CUDA. No local H100 was available for timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [628](https://github.com/Layr-Labs/tpow.fast/pull/628) | AbdelStark | 1291.269 | 1291.123 | 1400.07 | 370.34 | 0.2408 |
| [852](https://github.com/Layr-Labs/tpow.fast/pull/852) | 0x471 | 1299.660 | 1299.013 | 1409.59 | 368.27 | 0.4330 |
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3094](https://github.com/Layr-Labs/tpow.fast/pull/3094) | 0x471 | 1317.765 | 1316.833 | 1415.07 | 364.02 | 0.2042 |
| [3098](https://github.com/Layr-Labs/tpow.fast/pull/3098) | 0x471 | 1319.099 | 1317.743 | 1417.50 | 363.34 | 0.3352 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |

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
