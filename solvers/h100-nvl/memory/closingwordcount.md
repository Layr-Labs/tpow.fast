# Read the two closing matrices in rows of 128 words

Only tpow_solver.cu changes against my PR 3230. The ordinary 32 KiB transfers for W3 and W4 now use thirty two rows of 1024 bytes instead of sixteen rows of 2048 bytes. The base address, byte count, eight byte word, promotion setting and storage are unchanged. This tests whether changing the row geometry helps the engine that carries out the transfers. The full regular stages have no added transfers or synchronization points.

My earlier local builds at two row widths and the new result of jrusakie PR 3297 prompted this test. PR 3297 also changed embedding, polling and store policy setup from PR 3246. It used the split closing implementation. I kept my original schedule and changed the one width, with a compile time check that the front still uses its existing paired maps. The combined PR 3297 exceeded the promoted median but fell below both PR 3246 and PR 3230. The final three averaged 0.160 TOPS above PR 3230. A new measurement is needed for the isolated setting.

The coordinate for panel p, column c in layer three uses block number 16p plus c. Layer four starts 512 blocks later. The row coordinate is the block number times 32. For each of the 1024 tiles I expanded the shape, row pitch, column, step and all eight byte positions of a word. The requests cover the 33554432 bytes in the original order. Both optimized and sanitized host tests passed. I rejected eight wrong maps for each of the two narrower row widths. Shape, column, step and pitch faults were included.

Only three device functions change on CUDA 13. The ordinary closing square retains 4680 instructions and the side kernel retains 5400. The eight block kernel grows by 24 to 2240, including extra uniform shifts and logic. The 512 byte row version had the same counts. There are no changes to register counts or stack sizes on either compiler. All CUDA 13 functions use zero stack. The CUDA 12.8 square keeps its eight byte stack. A separate three dimensional version used the same device code at both row widths but enlarged all three functions on CUDA 13 and increased stack use on CUDA 12.8. I omitted it here.

Host fixtures, activation, weight, prefetch and distance checks passed. The single writers and the previous phase check of PR 3230 remain. The fixed delay in every worker stays at 26.5 seconds before CUDA. No local H100 was available for timing.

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
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3246](https://github.com/Layr-Labs/tpow.fast/pull/3246) | 0xChqrles | 1325.236 | 1324.896 | 1423.38 | 362.35 | 0.2898 |
| [3297](https://github.com/Layr-Labs/tpow.fast/pull/3297) | jrusakie | 1324.499 | 1324.473 | 1424.59 | 362.75 | 0.1896 |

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
