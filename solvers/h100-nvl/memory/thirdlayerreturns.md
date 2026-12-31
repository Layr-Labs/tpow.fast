# Separate third-layer reader returns from producer counts

The regular path through layers three and four previously sent 48 producer votes and 16 returns to one word per row. I want to test whether a writer polling for reuse benefits from watching only the returns. Separating directions also means that the reader sees only writes announcing new data. The cost is a second sector and another address. Each poll still reads a single 32-bit word.

I changed y3_epoch_wait and the destination of the regular return in layer four. The four 128-byte rows and the clear interval are unchanged. For zero-based visit i the reader tests word zero against 48 times (i + 1). The writer tests word eight in the same row against 16 times (i + 1) before reusing the overlapping data of that visit. The original targets were 64i + 48 and 64i + 64. Each regular row has 16 producers contributing three units each. The final producer visit still has three individual releases per producer, one from each warp group. All 16 readers return one unit each. The next publication to the same row requires all the previous returns. Both counters fit in 32 bits for the full visit range.

The step ten return follows the existing observation of completion for step eleven. The producer still waits at step fourteen on revisiting the row. The additional rows, the first-layer protocol and the projection requests are unchanged. I retained the release additions and acquire polls. The step numbers here start at zero.

I replayed 2,676,960 reachable counter comparisons and 64,408 shuffled row visits across eleven sizes on the CPU. I checked the separate final votes and ran seven fault cases per version. I also ran the replay with address and undefined behavior sanitizers. An analogous change for the opening increased the CUDA 12.8 regular reader frame from 32 to 40 bytes and added three local accesses. I left that version offline.

Against my independent projection control based on PR 3053, three of 79 device functions change on each compiler. CUDA 13.4 generates 4672 instructions for the 4 by 4 closing kernel with 168 registers and no stack. The other two changed kernels have 2216 and 5408 instructions and zero stack. CUDA 12.8 keeps the existing eight-byte frame and four local accesses in the 4 by 4 closing kernel. I compared the counts of matrix operations, release additions, barrier five and proxy fences for each changed function.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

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
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3191](https://github.com/Layr-Labs/tpow.fast/pull/3191) | jrusakie | 1325.053 | 1324.199 | 1422.97 | 362.79 | 0.2647 |
| [3192](https://github.com/Layr-Labs/tpow.fast/pull/3192) | 0x471 | 1323.125 | 1322.728 | 1425.61 | 363.16 | 0.3196 |
| [3193](https://github.com/Layr-Labs/tpow.fast/pull/3193) | jrusakie | 1323.757 | 1323.464 | 1422.77 | 363.12 | 0.2161 |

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
