# Pair the shared loads for the smaller opening cluster

## Experiment

I started from all fourteen files of PR 3053. I changed the four by two cluster for layer two. In PR 3150 a different request schedule for this cluster lost 38.941 TOPS compared with PR 3013. My PR 3154 changed the four by four cluster and scored 1322.632, down 0.834 from PR 3053. I used its compiled function to compare the load widths. I kept the requests in place and tried to reduce the number of shared instructions instead.

Prior solvers by ercw, omarespejel, akki-rock05 and vuongDang grouped bias pairs into four-word loads. PR 2907 has a second global table. I used the spare bank that is already reserved in shared memory on the four by two opening tiles. The original table still arrives with the same transfer. During the first visit a block builds the new ordering once from the original table. There is no change in global memory allocation, layout or traffic for the bias table.

## Address mapping

Number the pairs from 0 to 31 and the four lane classes from 0 to 3. A pair j for class l has its first word at 8j + 2l in the original table. In the copy it is at 16 times the integer quotient of j by two, plus 4l and twice the low bit of j. That places both pairs in one aligned run of four words. The copy preserves the order of the two words within each pair, including the existing bank swap in weight preparation.

Eight pairs are read early in step 14 in this cluster, compared with eleven in the large clusters. That makes an even split for both groups. I read pairs 0 through 7 with four wide loads, and the remaining 24 pairs with twelve wide loads during conversion. Both groups use the same second table. For each even j the byte offset for the four words is 32 times j plus 16 times the lane class, relative to the second bank. All four words are needed, and every address is divisible by 16.

## Ordering

The compile-time condition selects only the four by two opening cluster in CUDA 13. It has a single role, in layer two. The original table in bank zero is loaded once with step 2 of visit zero. Each reader waits for that step. I inserted the copy after step 13 of the first visit, before the existing early reads in step 14. Threads 0 through 255 each copy one word. All 384 threads reach the same block barrier before the first read from the new bank. The condition on the visit number is uniform within each block.

The new table occupies byte offsets 1088 through 2111 relative to the storage base. The following barrier region starts at 2112 and the first weight panel starts at 3072. No extra shared memory was allocated. Neither the closing kernel nor the other opening tiles use the new path.

## Compiled results

In CUDA 13.4 the smaller opening function has 2040 instructions, 160 registers and zero stack, exactly as in PR 3053. Its loop containing 64 matrix instructions has 1649 instructions, compared with 1647. Both have twelve wait sites in this loop. These static counts include the first-visit copy and synchronization. My comparison build reads the first eight pairs in the original order. It has 2048 instructions and 160 registers. It uses 20 loads per visit instead of 32. In both builds the other 78 functions match PR 3053, and all 79 match in CUDA 12.8.

## Checks

I checked the shared load offsets in the compiled loop, including natural alignment for every lane class. Moving any one of the sixteen offsets by sixteen bytes made the checker reject the listing. I also tested the resulting addresses in a separate host harness. It checked the words across all four opening roles. The test rejected ten deliberately corrupted cases in the wide CUDA 13 build. Separate checks covered the host test vectors, matrix layout, writers, cluster ordering and compiled waits.

Warp zero retains the extra phase observation from PR 2870 in the closing kernel. Every worker retains the fixed 26.5 second initialization wait. No local H100 timing is available. These loads use the same bytes. Each is twice as wide as before. I want to learn whether the lower instruction count saves time in this cluster.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [111](https://github.com/Layr-Labs/tpow.fast/pull/111) | ercw | 1230.324 | 1230.164 | 1377.80 | 356.58 | 0.1115 |
| [332](https://github.com/Layr-Labs/tpow.fast/pull/332) | omarespejel | 1248.432 | 1243.471 | 1383.29 | 354.79 | 1.3748 |
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2693](https://github.com/Layr-Labs/tpow.fast/pull/2693) | akki-rock05 | 1312.747 | 1312.933 | 1420.14 | 361.82 | 0.1499 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
| [3150](https://github.com/Layr-Labs/tpow.fast/pull/3150) | ymym-tymblack | 1287.217 | 1286.637 | 1462.59 | 353.20 | 0.3220 |
| [3154](https://github.com/Layr-Labs/tpow.fast/pull/3154) | 0x471 | 1322.632 | 1322.276 | 1425.61 | 363.14 | 0.2432 |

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
