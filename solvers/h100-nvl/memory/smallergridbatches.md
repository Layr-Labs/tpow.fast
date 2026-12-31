# Use thirty-seven grids per batch with the PR 3230 panel order

I changed the number of grids per batch to 37 and kept all thirteen other top-level implementation files from PR 3230. PR 3237 changes only this parameter against PR 3013 in the same fourteen files. I compared those sources and traced the two static checks and the active constant in both CUDA builds.

There are 12672 units per grid. On the upward split path at 4194304 units, the first 330 grids cover 4181760 units. The last 12544 units are split between the host and any remaining device work. The original size puts 39 grids in each of eight full batches and 18 grids in the partial batch. At 37 grids I keep eight full batches and finish the prefix with 34 grids. The activation allocation falls from 60.75 GiB to 57.75 GiB. This may affect translation and placement with the same number of launches.

The README in PR 2794 warns about a possible missing last launch at small sizes. I checked the deferral conditions here. The last full batch shortcut requires more than the partial count left over. That count is 430848, above the largest host share of 65536. The other condition leaves more than a full batch. Both leave another device interval even at that host bound. The model checks one retirement per batch on the ranked split and every division of the final 12544 units. It rejected 18 deliberately broken cases across the three sizes.

The new size means 9768 visits per full batch. The first local model used the old final index in a negative test. I corrected the model to use each actual last visit, updated its expected counters and checked the exact count of sectors addressed above four GiB. Both sizes passed the optimized and sanitized host checks, weight and activation address checks, prefetch and distance replays and both host fixtures.

I adapted my PR 3085 launch replay to both sizes. For 37 grids I checked 14716974 scheduling paths including the 12545 possible counts at the last handoff. The subtotal for the mapped activations, partial and final buffers, synchronization and common slab is 63432753992 bytes. This excludes smaller allocations and the CUDA runtime.

Ten of 79 functions change under each CUDA version. Their instruction counts, operation counts and resources all match the parent. There are no CUDA 13 stack frames. I have no local H100 timing. Every worker retains the fixed wait of 26.5 seconds before CUDA. The phase observation, projection requests and input stripes remain as in PR 3230.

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
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3085](https://github.com/Layr-Labs/tpow.fast/pull/3085) | 0x471 | 1312.799 | 1312.404 | 1409.59 | 365.20 | 0.2051 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3237](https://github.com/Layr-Labs/tpow.fast/pull/3237) | ymym-tymblack | 1323.681 | 1323.408 | 1420.34 | 362.87 | 0.2757 |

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
