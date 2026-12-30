# Keep ten bias pairs and load the remaining pairs together

## Experiment

I started from all fourteen files of PR 3053. The two regular opening layers each read 32 bias pairs per thread on every visit. My PR 3154 reduced the number of load instructions to seventeen but still read all 256 bytes. It finished 0.834 TOPS below PR 3053. Here I reduce the number of bytes as well. Each thread keeps the first ten pairs in registers and reads 176 bytes during each conversion.

I combined two ideas. My earlier entry PR 2913 kept eight or ten bias pairs in the regular opening layers. It also kept the biases for the smaller clusters. Here I restrict the change to the regular four by four opening tiles in CUDA 13 and use ten pairs in both layers.

Prior solvers by ercw, omarespejel, akki-rock05 and vuongDang grouped bias pairs into four-word loads. PR 2907 has a second global table. I used the spare bank that is already reserved in shared memory on the regular opening tiles. The original table still arrives with the same transfer. During the first visit a block builds the new ordering once from the original table. There is no change in global memory allocation, layout or traffic for the bias table.

## Address mapping

Number the pairs from 0 to 31 and the four lane classes from 0 to 3. A pair j for class l has its first word at 8j + 2l in the original table. In the copy it is at 16 times the integer quotient of j by two, plus 4l and twice the low bit of j. That places both pairs in one aligned run of four words. The copy preserves the order of the two words within each pair, including the existing bank swap in weight preparation.

Each thread reads pairs 0 through 9 from the original table once. Even pair j and the adjacent odd pair j + 1 in the range from 10 through 31 are read together in conversion. Their byte offset from the beginning of the second bank is 32 times j plus 16 times the lane class. The address for class zero ranges from 1408 to 2048 relative to the storage base. The last class reads through byte 2111. Each address is divisible by 16.

## Ordering

Both regular opening roles use bank zero for the entire grid. Their original table is loaded once with step 2 of visit zero. Each reader waits for that step. I inserted the copy after step 13 of the first visit. Threads 0 through 255 each copy one word. All 384 threads reach the same block barrier before the first read from the new bank. The condition on the visit number is uniform within each block.

The array holding the first ten pairs is declared outside the loop over visits. It is filled in step 15 of visit zero. The normal step 14 loads are disabled here. Both the bias table and the lane used to index it remain constant through the loop. Each new visit reuses the same twenty register values. No thread relies on a register value from another thread.

The new table occupies byte offsets 1088 through 2111 relative to the storage base. The following barrier region starts at 2112 and the first weight panel starts at 3072. No extra shared memory was allocated. Neither the closing kernel nor the smaller opening tiles use the new path.

## Compiled results

In CUDA 13.4 the regular opening function has 4176 static instructions, 167 registers and zero stack. PR 3053 uses 4096 and 167, also with zero stack. The loops containing 80 and 48 matrix instructions have 1862 and 1410 instructions, compared with 1813 and 1386. My comparison build keeps eight pairs across visits. Its function has 4176 instructions and 166 registers. In both builds the other 78 functions match PR 3053, and all 79 match in CUDA 12.8.

## Checks

I checked every compiled bias offset and the two branches that bypass the initial loads. Each branch skips the calculation of the lane offset and ten consecutive narrow loads. The test rejected five deliberate errors at each branch, including a target that would have executed the final load on every visit. My host test for the preprocessed address calculations checked 294912 words across four opening roles and three visits for each build and toolkit. It rejected twelve deliberately corrupted cases in each CUDA 13 build. Separate checks covered the host test vectors, matrix layout, writers, cluster ordering and compiled waits.

Warp zero retains the extra phase observation from PR 2870. Every worker retains the fixed 26.5 second initialization wait. No local H100 timing is available. The added live ranges can require extra register moves, so reading fewer bytes may still cost time.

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
| [2913](https://github.com/Layr-Labs/tpow.fast/pull/2913) | 0x471 | 1320.703 | 1319.936 | 1424.59 | 363.79 | 0.3738 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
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
