# Return the third layer buffer from warp eight of each regular square block

## Experiment

I used my PR 3053 with independent 8 KiB projection weight transfers. This control keeps the original host allocation order of PR 3053 and matches all 79 local CUDA 13.4 functions of my PR 3022.

In PR 3174 I used the ordinary observation of step 11 to return storage from the first warp. The release then followed the request for step 12 by the same lane. Despite the shorter listing, PR 3174 lost 14.170 TOPS against PR 3022. I also compared its five trial times to PRs 3168, 3170, 3171, 3172 and 3173. All six had the same five starting temperatures. PR 3174 lost all 25 comparisons at corresponding positions. Relative to the median reference time at each position, the additional elapsed time ranged from 61.573 to 68.401 ms. The sources differ in other details, so I cannot infer the latency of a specific instruction from this comparison.

I wanted to separate the storage return from the next transfer. The last group retires two matrix stages together. It has no return of its own for slot zero until it has begun the next stage. That gives it a different position in the schedule from the first group.

## Ordering

In a regular 4 by 4 closing square I chose the elected lane of warp eight, the first warp of group two. This version uses the normal observation of step 11 on that warp. It sends the same release addition before issuing the matrix work for step 11. The other regular shapes retain their earlier observation and their original lane. The supplemental path is unchanged.

The first twelve input steps read exactly the 24 panels per row that the writer can overwrite. The last of those steps uses slot one and phase one. At step 11 all three groups wait for that input. The first warp needs the release of step 10 before it can request step 12. Group two waits for the step 11 input and issues its work before releasing step 10. Consequently the new return can go out without waiting for the first warp to post step 12.

I checked all 32 possible elected lanes of that warp, as well as the unchanged other readers. A graph for sixteen ranks and three groups per rank covers steps 8 through 12. It delays each completion until all ranks have posted the transfer. I checked the earlier and ordinary observations on both warps. A synthetic dependency of the step 12 posting on the next output creates a cycle for the first warp using the ordinary observation. It does not create that cycle with warp eight. In the actual solver step 12 uses the already published current visit.

I replayed 9989 regular visits with the actual schedule header. The C++ test accounts for 1278592 logical panel reads and the last use of 958848 overwritten panels. It rejected six injected faults in optimized and sanitizer runs.

## Compiled result

I also compiled a version with the same warp performing the separate observation during step 10. Only the regular closing function changes in either version. For the earlier observation it has 4672 instructions on CUDA 13.4 and 5016 on CUDA 12.8 with 128 static phase checks. This version has 4656 and 5000 instructions respectively with 125 checks. Both use 168 registers. The stack frame stays at zero bytes on 13.4 and eight bytes on 12.8.

I checked the mask that clears the low five thread bits, the comparison to 256, the step guard, the branch on a wait for the second slot and the release addition with its memory barriers. In both builds the check rejected twelve individual instruction changes.

I reversed the preprocessed edits and checked the host vectors, matrix and activation addresses, prefetch coverage and cluster handoffs. I have no local H100 timing. The extra observation from PR 2870 in the elected lane of warp zero before issuing step three stays in place. Every worker retains the fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2219](https://github.com/Layr-Labs/tpow.fast/pull/2219) | AbdulRashidReshamwala | 1311.590 | 1311.784 | 1415.68 | 366.40 | 0.1906 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2841](https://github.com/Layr-Labs/tpow.fast/pull/2841) | djolertrk | 1321.861 | 1320.800 | 1416.49 | 363.30 | 0.3370 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3163](https://github.com/Layr-Labs/tpow.fast/pull/3163) | 0x471 | 1323.622 | 1323.287 | 1423.99 | 363.18 | 0.2170 |
| [3173](https://github.com/Layr-Labs/tpow.fast/pull/3173) | 0x471 | 1323.167 | 1323.154 | 1425.41 | 363.03 | 0.1123 |
| [3174](https://github.com/Layr-Labs/tpow.fast/pull/3174) | 0x471 | 1310.118 | 1309.932 | 1432.30 | 365.48 | 0.2619 |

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
