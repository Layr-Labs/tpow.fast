# Read the last sixteen bias pairs together in layer four

## Experiment

I started from all fourteen files of PR 3053. The regular fourth layer keeps the first five bias pairs across visits and reads the remaining twenty-seven pairs during conversion. I kept its first five pairs. I now read pairs 5 through 15 in the original order and read pairs 16 through 31 with eight four-word loads. On visits after the first this takes nineteen instructions for the bias reads in place of twenty-seven. It moves the same 216 bytes per thread.

Prior entries by ercw, omarespejel, akki-rock05 and vuongDang grouped reads of adjacent bias pairs. PR 3079 put a second copy of the third and fourth layer biases in global memory. Like my PR 3154, this version makes a copy in shared memory on the first visit only. I restricted it to the last half of the fourth layer table to reduce the number of live registers during the early part of the conversion. I placed an existing compiler scheduling marker just before the first wide load.

## Address mapping

In the regular four by four cluster, bank zero contains the original bias for all visits. Its first word is at byte 114752. A thread in lane class l needs two adjacent words starting at 8j + 2l in this bank for pair j. In the copy they start at 16 times the integer quotient of j by two, plus 4l and twice the low bit of j. That puts pair j and the following pair together for each even j. It preserves the order of the two words in each pair.

Threads 128 through 255 each copy one word. Both the original and the copy are indexed in groups of sixteen words, so this operation leaves the first 128 words of the second bank untouched. The copied range begins at byte 116288 and ends at 116799, immediately before the next barrier region. The original table is loaded once with step 2 of visit zero. Each reader waits for that step. The new path uses only the regular fourth layer in CUDA 13.

## Synchronization

I put the copy and the block barrier between steps 11 and 12 on visit zero. This placement matters. On even steps, group two queues its work and delays its arrival at gate 6 until the following odd step. Warp zero waits at gate 6 for the return. A block barrier between steps 12 and 13 would prevent group two from making that arrival. I found that cycle in four earlier local builds and excluded all four before submission.

Step 11 finishes the previous pair. Group two has posted its arrivals for steps 10 and 11 before reaching the new barrier. The next pair starts after every thread has finished the copy. The condition on the visit number is uniform for all 384 threads. I verified the placement in the preprocessed source and the compiled listing. I also modeled the dependencies of the local return gates and checked that the earlier four placements fail this test.

## Compiled results

In CUDA 13.4 the regular closing function has 4704 static instructions, 168 registers and zero stack, compared with 4696 instructions and 168 registers for PR 3053. The loop with the projection has 1994 instructions, up from 1980. It contains sixteen narrow bias loads including the five initial reads, and eight wide loads. The other 78 functions match PR 3053 and all 79 match in CUDA 12.8.

Starting the wide reads earlier, at pair 12, produced eight stack bytes and one local load. I excluded that build. Moving the first wide read to pair 16 left no local loads or stores. I checked the address arithmetic and all 24 compiled bias offsets. The listing checks rejected 28 changes to the offsets, lane masks and base address, and 142 deletions of matrix or synchronization instructions. A separate host test checked 73728 bias pairs per build and toolkit. It rejected twelve deliberately corrupted cases in each CUDA 13 build. I also tested the host vectors, matrix layout, writers and cluster ordering.

Warp zero retains the extra phase observation from PR 2870. Every worker retains the fixed 26.5 second initialization wait. No local H100 timing is available. The added address calculation and wider reads can outweigh a reduction in instruction count.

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
