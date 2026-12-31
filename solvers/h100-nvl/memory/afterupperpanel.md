# Announce the upper panel before checking the previous return

This is the other order in the comparison I began with PR 3227. At the transition into the next tile the last return for step fifteen must be observed before any new step three credit can reach its owner. On CUDA 13 I use the elected lane of warp four for the check on all sixteen ranks. This is the warp that handles the upper panel. Announcing the byte count first may overlap the completion of a remote copy with a delayed observation of the previous phase.

I started with the same fourteen implementation files as PR 3227. In post_x1_part<false> the elected lane now announces 12288 bytes, checks phase one at the empty barrier offset 24 and only then branches on column three. These are separate counters. The announcement contributes to the ready barrier at offset eight. Column three still checks its row condition before transferring any upper data. The barrier for releasing step one of the new turn requires warp four to arrive. It does so after checking the old return, regardless of which column it owns. The issuer of step three must pass the release gate and every returning peer needs the corresponding transfer first.

Against PR 3227 the regular closing square has the same 4680 static instructions, 168 registers and zero stack bytes on CUDA 13.4. The fourth layer loop has 1942 instructions, including 76 phase checks, 181 branches and 72 integer matrix instructions. The listing now places the arrival ahead of the phase test. I checked that a successful retry rejoins the path at the column test. Only the regular closing function changes. The CUDA 12.8 path keeps the original division of the observation work between warps zero and four and matches all 79 control functions.

For each order my model checked 272 events, 80 replies, every elected lane and 164720 observations of the previous turn over 10296 visits. It rejected six altered dependency graphs per order, three wrong phase histories and thirteen damaged instructions in each changed listing. I ran both host fixtures and rechecked the matrix, activation, prefetch and single block distance paths. The original memory fences and contribution thresholds remain. No local H100 timing is available.

The fixed wait of 26.5 seconds before CUDA remains identical in every worker. I kept the original guarded setup stores and the projection layout from PR 3204.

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
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3200](https://github.com/Layr-Labs/tpow.fast/pull/3200) | 0x471 | 1322.221 | 1322.014 | 1426.22 | 363.07 | 0.2620 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |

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
