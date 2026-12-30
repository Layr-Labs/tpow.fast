# Publish the previous first layer output before the step zero batch

## Experiment

I used my PR 3053 with independent 8 KiB projection weight transfers. This control uses the host allocation order of PR 3053 and all 79 local CUDA 13.4 device functions match PR 3022.

My PR 3179 recovered 9.350 TOPS against PR 3178 by replacing the added block meeting in the third layer with separate group meetings. It remained 1.304 below PR 3022. I kept the original store permission check and examined a different point where a block already meets.

The first layer tells the next layer that the previous row is available during step zero of a continuing visit. The control places this publication just after committing the eight products of the current step zero. I moved it just before the matrix fence and first product of this step. I want to let the next layer get an earlier start on reading the row. The possible cost is a delay to the group that has to wait for the other writers before beginning its batch. All steps count from zero.

## Order and safety

In the first layer the continuing visit observes step zero during the previous output conversion. The request for step one remains before the publication. I left the first layer input buffer in the original two halves with the early returns at steps 6 and 14. The other roles retain the existing order.

The regular 4 by 4 square still uses barrier five with 384 participants. Eleven warps arrive. Warp one waits there and thread 32 issues one release adding three to the original row counter. Every prior store precedes this meeting. Sixteen blocks contribute the required 48. The next layer still needs to return the other 16 before the writer may replace overlapping data. I kept the first and last visit paths. On the first visit there is no previous output. The last output still uses the exit path.

I checked the two orders on graphs with one, two, three and seven visits. The checks include sixteen ranks, three groups and twelve warps per rank. Fourteen negative cases included a missing warp or vote, an incorrect contribution and a cycle caused by making the request preceding publication depend on the publication itself. The host replay checked 958848 overwritten third layer panels in both visit directions.

## Compiled result

The first layer release moves from after 88 integer matrix instructions to after 80 in the opening listing on both toolkits. The listing includes another role before this section. Only the opening square changes. It keeps 4096 instructions and 167 registers on CUDA 13.4 and 4488 instructions and 168 registers on CUDA 12.8. Both listings have 97 phase checks and 128 integer matrix instructions.

I checked the barrier number, participant count, waiting warp, publishing lane, release ordering, amount and location in the listing. Ten single instruction changes per listing were detected. I reversed the preprocessed edits and checked the known vectors, matrix and activation addresses, prefetch coverage and cluster handoffs. I kept the extra PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [726](https://github.com/Layr-Labs/tpow.fast/pull/726) | LotorSec | 1296.141 | 1296.581 | 1404.12 | 369.34 | 0.1206 |
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1427](https://github.com/Layr-Labs/tpow.fast/pull/1427) | 0x471 | 1308.804 | 1308.437 | 1415.68 | 366.13 | 0.3368 |
| [1429](https://github.com/Layr-Labs/tpow.fast/pull/1429) | 0x471 | 1305.139 | 1302.795 | 1407.57 | 366.99 | 0.8527 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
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
| [3178](https://github.com/Layr-Labs/tpow.fast/pull/3178) | 0x471 | 1313.634 | 1312.683 | 1423.78 | 364.66 | 0.3770 |
| [3179](https://github.com/Layr-Labs/tpow.fast/pull/3179) | 0x471 | 1322.984 | 1322.896 | 1427.03 | 362.70 | 0.2077 |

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
