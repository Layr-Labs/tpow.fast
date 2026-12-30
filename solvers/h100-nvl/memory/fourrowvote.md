# Use the projection signal to confirm the final panel is free

## Experiment

I made one change to the regular closing path of PR 3123 in CUDA 13. I removed the arrival and the wait on barrier thirteen from vote_x1_early. I left this helper intact in CUDA 12. Group one still sends one vote per destination block to the sender in column one. This sender still requires four votes from its row before reusing the 12 KiB slice.

## Why this may help

I first compiled a version in which each of the two readers sent its own vote. This removed a local wait while increasing the remote count to eight. When I tested that dependency graph I found a second path between the same two groups in the existing code. I can remove the local wait and keep the original message count. I want to see whether this cuts the cost of the transition into the projection.

## Which checks still happen

The slice covers rows 96 through 191 of the first activation panel. Group zero never reads those rows. Group one consumes the last 32 rows of its 64 there. Group two consumes the final 64. Each of these readers must finish before the next write.

Group two waits for all its large products in step fifteen. It then queues the projection and arrives on fourteen. Group one passes the corresponding synchronization between its sixth and seventh large products. When it reaches the vote, its own wait allowing two outstanding batches has retired its first four products. Those four are the ones that read the lower panel. It also knows that group two has completed all eight. I kept the original signal at six and compile time checks on the active path. This change depends on that remaining signal.

The votes only happen if another visit follows. All other release counters, the four projection weight votes and the readiness checks of the next visit stay in place. I kept the extra observation in the elected lane of warp zero from PR 2870 before step three on the twelve ranks outside column three.

## Verification

I checked the lane selection for all sixteen ranks. Each of the four blocks of a row sends exactly one vote to its own column one. Missing, repeated and substituted senders failed 48 tests. I checked alternating phases for one and two visits, for the regular 9989 visits and for the final 4611. My ordering model rejected eleven missing edges. The first version correctly found that another path still ordered the votes in a variant with both signals. I added a separate check on the required participants of any barrier that remains. The preprocessed source test reversed the change and compared all eleven stage expansions with PR 3123. Seventeen deliberate edits failed in CUDA 13 and eighteen in CUDA 12.

In CUDA 13.4 the closing region has 1971 instructions against 1982, with sixteen large and small matrix dependency waits. I checked the order around the four, six and eight product commits. I also checked the vote, the two participants on fourteen, the final dependency wait of the large multiply and the eight projection multiplies. Deleting any one of the 22 selected instructions failed the test. The first and last small products moved from slots 310 and 323 to 299 and 312 after the large dependency wait. The following wait moved from 410 to 399. These are counts in the listing. The complete kernel has 4680 instructions, 168 registers and zero stack bytes. All other 78 functions match PR 3123 and all 79 match in CUDA 12.8.

The host matrix, known answers and cluster checks passed. None of these tests measure elapsed time on an H100. The single writers and the fixed 26.5 second initialization wait are unchanged for all workers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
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
