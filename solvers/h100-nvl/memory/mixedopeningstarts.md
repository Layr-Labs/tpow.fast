# Read four starting values at a time in seven reset groups

Only tpow_solver.cu differs among the fourteen implementation files of my PR 3313. On CUDA 13 I use a 128 byte aligned table of 32 identical words. In each regular opening loop every thread reads a vector of four starting values for each of the first seven groups. This supplies 28 values while keeping the other 100 assignments. All lanes read the same address for any one vector. I used the PTX L1 eviction hint to favor reuse. It offers no guarantee of a cache hit.

I also tried spacing the vectors by 64 bytes instead of 16. In the full CUDA 13.4 compilation both choices reduce the opening function from 4096 to 4056 instructions and keep 167 registers and zero stack. I took the smaller table. From the last dependency wait the last store moves from position 396 to 377 in the first layer and from 399 to 379 in the second. The sums of encoded stalls through the loop branch, counting at least one per instruction, change from 541 and 560 to 542 and 554. A reduced address model gave different sums so I used the full build for this comparison. The load latency, other warp groups and conditionals can dominate these small changes. I had no local H100 for timing.

The table and address checks covered 1024 starting values in the two loops and rejected ten invalid edits. I traced the reads of all sums through packing to the eight stores and the subsequent reuse of each sum register. Each CUDA 13 loop rejected 373 instruction deletions and eight source substitutions. Only one of 79 functions changes on CUDA 13.4. The CUDA 12.8 fallback keeps all 79 functions from PR 3313 unchanged. Both versions passed the host fixtures and phase checks. The fixed delay in every worker remains 26.5 seconds before CUDA.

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
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3139](https://github.com/Layr-Labs/tpow.fast/pull/3139) | 0x471 | 1322.651 | 1321.998 | 1424.80 | 362.98 | 0.2248 |
| [3141](https://github.com/Layr-Labs/tpow.fast/pull/3141) | 0x471 | 1323.508 | 1323.023 | 1424.39 | 362.84 | 0.3167 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3311](https://github.com/Layr-Labs/tpow.fast/pull/3311) | 0x471 | 1325.131 | 1324.921 | 1426.22 | 362.35 | 0.2009 |
| [3313](https://github.com/Layr-Labs/tpow.fast/pull/3313) | 0x471 | 1324.742 | 1324.203 | 1423.78 | 362.58 | 0.2751 |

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
