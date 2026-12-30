# Let each third layer group acquire the old row independently

## Experiment

I used my PR 3053 with the independent 8 KiB projection weight transfers of PR 3022. That control matches all 79 local CUDA 13.4 functions of PR 3022 and uses the host allocation order of PR 3053.

My PR 3174 moved a return in the fourth layer to its ordinary read of step 11. That left the return behind the request for step 12. It lost 14.170 TOPS against PR 3022. It also lost all 25 trial positions against PRs 3168, 3170, 3171, 3172 and 3173 at the same five starting temperatures. I am testing how much delay the producer actually needs to expose. This time I keep the separate observation by warp zero of the fourth layer at step 10.

In the regular 4 by 4 square the third layer issues step 15 during step 14. The last arrival for that slot has a second job in the control. It prevents all three groups from consuming step 15 until the fourth layer has released the overlapping part of the previous row. The arithmetic can proceed with the inputs alone. Only the stores need that release.

I combined the ordinary arrival and byte expectation at issue and removed the separate arrival for this one case. PR 3178 was still validating at preparation. Its one elected lane acquires the old row for the entire block. Here I use one elected lane in the first warp of each of the three groups. After it commits the eight operations of step 15, each group waits at its own 128-thread barrier before the final matrix wait. This spends two extra acquire loads to let a group leave as soon as its own check completes. The barrier identifiers are one, two and three. The earlier publication at step zero has finished using them by this point. On the first visit there is no previous row, so I skip this new meeting. The smaller shapes keep the old code.

## Order and coverage

Each check of the overwrite permission uses the same acquire load at the same row address. On visit i greater than zero the threshold is 64 times i, including the 48 publication votes and the 16 returns of the previous visit. Each return follows the observation of the second slot that covers the last overlapping pair of panels. I checked the even and odd orders and all 958848 overwritten panels in a host replay of 9989 visits.

At step 15 group two signals group one before the meeting. It also returns the step 14 input after its wait with one batch outstanding. The first warp needs that return to post the next step zero before it can join the meeting in group zero. I checked this order in a dependency model with 16 ranks, three groups and twelve warps per rank. Making the paired return depend on the result of group two's own later meeting created a cycle in the model. The first, interior, final and single visits passed with the order in this patch.

## Compiled result

Only the regular closing function changed. On CUDA 13.4 the control and the candidate have 4664 instructions, 152 integer matrix instructions, 128 static phase checks, 168 registers and no stack. On CUDA 12.8 the count changed from 5016 to 4984 and the 8 byte frame disappeared. I checked the two acquire loads, the scale of the threshold, the retry target, the group two handoff, the group meeting and the final wait. The listing check caught twenty single-instruction changes per candidate build. I reversed the preprocessed edits and checked the known vectors, activation and weight addresses, prefetch coverage and cluster handoffs. I have no local H100 timing.

I kept the PR 2870 phase observation by the elected lane of warp zero on the twelve ranks outside column three before the step three request. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [834](https://github.com/Layr-Labs/tpow.fast/pull/834) | AbdelStark | 1300.214 | 1298.975 | 1411.01 | 367.86 | 0.5138 |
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
| [3178](https://github.com/Layr-Labs/tpow.fast/pull/3178) | 0x471 | Pending at preparation | — | — | — | — |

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
