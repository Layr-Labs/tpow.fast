# Let each block request its own final weights after the row vote change

## Experiment

Each block now requests the 8192 bytes of projection weights it needs after retiring the upper activation panel. The program already supports this with TPOW_W5_MCAST set to zero. This single definition is the only change from PR 3135, which was still in validation at preparation of this note. I compiled both versions and checked the control against its public files.

## Why this may help

In PR 3135 the sender on row zero waits for the four blocks of its column. With independent requests it can start once its own rows are available. The same applies on the other three rows. This removes a dependence on the slowest block, at the expense of four source requests for the same column. The payload delivered to each destination is still 8192 bytes. I want to check this tradeoff now that the first small matrix product is earlier.

## Which checks still happen

Group two still waits for the first four products of the final large step before its local synchronization on three. Thread 256 sets the expected byte count on the local barrier and issues the transfer. Every projection consumer checks the completion phase. The regular CUDA 13 path still uses barrier fourteen between the signal from group two and group one in step fifteen. Only group one votes for the first new activation slice on behalf of the two readers. The activation sender in column one still waits for four votes.

I retained all the remaining storage releases and the observation in the elected lane of warp zero from PR 2870 before step three on the twelve ranks outside column three. The two signals after projection issue and the eighty independent register starts of PR 3123 are in the same order.

## Verification

I rebuilt the independent control by changing one definition in PR 3053. I checked the resulting CUDA 13.4 control against PR 3022. I also compiled the independent version with the register starts of PR 3123 alone. For this test I used both the starts and the activation vote change. I checked the active code with both toolkits, the lane assignments for all sixteen blocks, the 16 messages per transition and the model of the final two steps. The checks rejected 48 deliberately incorrect sender lists and eleven missing ordering edges.

In CUDA 13.4 the closing region has 1947 instructions versus 1971 for PR 3135. Both have sixteen matrix dependency waits. The projection weight transfer is now a local bulk copy 18 instruction slots after barrier three. The first and last projection products still appear at 299 and 312 after the large dependency wait and the next wait at 399. The kernel has 4656 instructions, 168 registers and no stack bytes. All 78 other functions match the independent control, as do all 79 functions in CUDA 12.8.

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
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | 1319.805 | 1319.096 | 1422.97 | 363.65 | 0.2179 |
| [3121](https://github.com/Layr-Labs/tpow.fast/pull/3121) | 0x471 | 1320.019 | 1319.504 | 1425.20 | 363.23 | 0.2554 |
| [3123](https://github.com/Layr-Labs/tpow.fast/pull/3123) | 0x471 | 1322.470 | 1321.777 | 1421.15 | 362.89 | 0.2693 |
| [3129](https://github.com/Layr-Labs/tpow.fast/pull/3129) | 0x471 | 1321.279 | 1320.531 | 1422.57 | 363.18 | 0.3730 |
| [3135](https://github.com/Layr-Labs/tpow.fast/pull/3135) | 0x471 | Pending at preparation | — | — | — | — |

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
