# Let the third group confirm the final two panels

## Experiment

Group two now checks both activation panels for the last large step in the regular CUDA 13 closing loop. Groups zero and one learn the result through their existing synchronization points. I kept the weight broadcast from PR 3053, the eighty independent assignments from PR 3123 and the two signal positions from PR 3129. The source change is confined to the two sites that check the panels.

## Which checks still happen

Group two checks the upper panel before the first four products and the lower panel before the remaining four. Its 128 threads arrive on barrier nine after the eighth product. All 128 threads of group zero synchronize on nine before the first product in step fourteen. That includes the elected lane which handles the earlier input requests. This lane still checks readiness on all the other steps as in the control.

The same group sends on four after its eighth product of step fourteen. Group one synchronizes on four before reading either panel in step fifteen. This works even though group one reads the lower panel first. The signal on fourteen is still between its sixth and seventh products. All release votes and projection weight checks remain in place. I kept the separate phase observation added in PR 2870 in the elected lane of warp zero before step three.

## Why this may help

I expect to issue fewer phase tests. Both paths still require the same activation transfers, and either group can stall if the third group runs late. PR 3039 tried this change with a different projection weight schedule. It beat PR 3037 by 0.630 TOPS on the median and lost 0.434 on the average of the last three. This is a new comparison on PR 3129. I also compiled an earlier signal from group zero and separate experiments in which group two signaled both consumers itself.

## Checks

I reversed both changes in all eleven preprocessed stages with each toolkit and compared them against the control. Fourteen separate changes to each expansion failed the source test. I checked the dependencies between groups and removed thirteen edges one at a time to confirm that the ordering checks detected them.

In CUDA 13.4 the closing loop drops from 1951 to 1922 static instructions. Phase checks fall from 80 to 71. It still has sixteen matrix dependency waits. I verified the upper and lower phase tests, all sixteen large products, both releases to the other groups and the position of the local reuse barrier. The instruction test detected 95 separate deletions. The kernel uses 4640 instructions, 168 registers and zero stack bytes. All other 78 functions match PR 3129 in CUDA 13.4 and all 79 match in CUDA 12.8.

The host matrix, known answers and cluster checks passed. None of these tests measure elapsed time on an H100. The single writers and the fixed 26.5 second initialization wait are unchanged for all workers.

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
| [3129](https://github.com/Layr-Labs/tpow.fast/pull/3129) | 0x471 | 1321.279 | 1320.531 | 1422.57 | 363.18 | 0.3730 |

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
