# Signal the second group halfway through the preceding step

## Experiment

In the CUDA 13 regular closing block, group zero now signals group one after issuing four of its eight large products in step fourteen. I moved the arrival on barrier four to that point. All eight products remain in one batch. The previous arrival followed the last product. PR 3129 was still in validation at preparation of this note. I started from its fourteen implementation files and changed only this signal.

## Why this may help

In the original order group two finishes issuing step fifteen and signals on nine. Group zero waits on nine, issues all of step fourteen and signals on four. Group one waits on four in step fifteen. I want to let group one begin filling the matrix queue sooner without changing how early group zero can start. I also compiled a version with the arrival immediately after the wait on nine and two controls with an earlier arrival on nine. Signaling earlier can hurt if the extra competition delays either of the other groups.

## Which checks still happen

Group zero still posts the inputs and waits for step fourteen. It passes the same synchronization on nine before the first product. Its arrival on four still has 128 participants. Group one still checks the upper and lower activation panels for step fifteen before its 128 threads synchronize on four. The signal has no role in releasing the storage for step fourteen. I kept all stage releases, the intermediate wait on fourteen, the four votes for projection weights and the separate readiness wait in each projection consumer. I kept the extra phase observation from PR 2870 in the elected lane of warp zero before step three.

All eight step fourteen products have the original shared activation and weight inputs. There is no new commit or matrix wait. The following large step commits after products four, six and eight. The CUDA 12 path and the smaller blocks retain their earlier placement. Group zero and group one still have their original data waits, unlike the tests in PR 3039.

## Verification

I reversed the source changes in all eleven preprocessed stages with each toolkit and compared them against the control. Eleven deliberate changes failed per toolkit. In the CUDA 13.4 closing region I checked the two senders, their two receivers, the intermediate stop and the sixteen large products. Deleting any one of these 21 instructions failed the test. The step fourteen batch still ends at its eighth product. The arrival on four now falls before product five.

I counted 1951 instructions in the closing region, including sixteen matrix dependency waits. The kernel uses 4664 instructions, 168 registers and zero stack bytes. All other 78 functions match PR 3129 with CUDA 13.4 and all 79 match in CUDA 12.8. The projection begins 310 slots after the last large matrix wait and ends its issue at 323. I checked the 128 starts and the eighty assignments between the last small multiply and the wait at 410.

The host matrix, known answers and cluster checks passed. None of these tests measure elapsed time on an H100. I left the single writers and the fixed 26.5 second initialization wait unchanged for all workers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2893](https://github.com/Layr-Labs/tpow.fast/pull/2893) | 0x471 | 1320.968 | 1320.022 | 1421.55 | 362.90 | 0.3719 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3039](https://github.com/Layr-Labs/tpow.fast/pull/3039) | 0x471 | 1324.939 | 1323.647 | 1427.64 | 362.31 | 0.3338 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | 1319.805 | 1319.096 | 1422.97 | 363.65 | 0.2179 |
| [3121](https://github.com/Layr-Labs/tpow.fast/pull/3121) | 0x471 | 1320.019 | 1319.504 | 1425.20 | 363.23 | 0.2554 |
| [3123](https://github.com/Layr-Labs/tpow.fast/pull/3123) | 0x471 | 1322.470 | 1321.777 | 1421.15 | 362.89 | 0.2693 |
| [3129](https://github.com/Layr-Labs/tpow.fast/pull/3129) | 0x471 | Pending at preparation | — | — | — | — |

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
