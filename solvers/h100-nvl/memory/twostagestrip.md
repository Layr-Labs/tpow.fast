# Spread additional strip work over the full period with two transfer stages

## Experiment

In my PR 3186 I tested 64 by 128 operations for layers one and two on the third warpgroup of each embedding block. It passed the ranked conformance test and 7182 audits but fell 274.025 TOPS behind PR 3185. Its median clock rose from 1438.38 to 1642.11 MHz even as power dropped from 366.35 to 331.76 W. This result motivated a different division of the input group's time.

PR 3187 was pending at preparation. I use its six-slot compact input ring. It holds a complete extra three-tile turn alongside the current three tiles. There are now 26880 bytes left in shared memory after the existing input, weight, bias, barriers and previous work.

## Changes

I made three changes together. Six input slots replace four. Each input group runs the same 192 extra tasks but spreads them across twelve intervals of 31 inputs each after the first two turns. In each interval the group executes one task after each even position from zero through thirty. The last task follows input index 377 of 384. Each group finishes reading before either partner can fill the next extra strip.

I use two 12 KiB stages. In each group three warp leaders post transfers, one 4 KiB input sector and two 4 KiB weight sectors. Each arrival includes the byte count for its own sector. Only the input leader adds the 512-byte bias to its first arrival of the task. All four warps wait for the full phase, execute two K32 instructions, wait for their completion and meet before the leaders refill this slot. The next slot was posted in advance. Each stage completes 32 phases per task. The unchanged allocation leaves 1536 spare bytes above the bias.

I retained the strip assignment, both cross-block publications, proxy fences, paired weight lookup and six-handle final output from PR 3186. In a full batch the regular opening produces the first 10216 strips of both layers and the four input groups produce the remaining 80. The closing sees all 10296. There is no change to the original input data, deferred work or fixed 26.5 second wait before CUDA.

## Checks

I replayed all positive prefix lengths through 10296, with detailed schedules at 652 lengths including every whole grid count and all period boundaries. I checked the two slots, phase and byte balance, including all 90 orders in which three senders can arrive and complete their transfers with each completion after its arrival. A model of both input blocks and the contracted regular readers passed 32 schedules. The phase and dependency checks together caught 21 deliberately broken cases.

I regenerated my two-layer CPU comparison from the source expressions. It matched an independent unpacked calculation on all 6291456 result bytes of 768 rows and 4096 columns across two layers, using 25769803776 signed products on each side. I also checked the supplied known vectors, common matrix and activation layouts, prefetch coverage and cluster handoffs.

Only the side function changes among 79 in each build against the independent projection control derived from PR 3053. I counted 9568 instructions on CUDA 13.4 and 10144 on CUDA 12.8 with 166 registers, zero stack and 68 static integer matrix instructions. I checked the begin, wait, two posts, refill, drain and four stores in the new loop and rejected 25 damaged listings per toolkit. I kept the extra PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. These are local models and compiled checks. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2183](https://github.com/Layr-Labs/tpow.fast/pull/2183) | sean-regents | 1281.115 | 1280.269 | 1437.56 | 354.71 | 0.4304 |
| [2190](https://github.com/Layr-Labs/tpow.fast/pull/2190) | sean-regents | 1296.897 | 1297.011 | 1418.11 | 368.88 | 0.2865 |
| [2195](https://github.com/Layr-Labs/tpow.fast/pull/2195) | 0x471 | 1288.235 | 1287.165 | 1444.18 | 353.64 | 0.3545 |
| [2774](https://github.com/Layr-Labs/tpow.fast/pull/2774) | 0x471 | 870.927 | 871.853 | 1648.90 | 311.76 | 0.6776 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2900](https://github.com/Layr-Labs/tpow.fast/pull/2900) | 0x471 | 1266.892 | 1266.031 | 1451.06 | 353.51 | 0.5074 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3185](https://github.com/Layr-Labs/tpow.fast/pull/3185) | 0x471 | 1303.747 | 1302.978 | 1438.38 | 366.35 | 0.2844 |
| [3186](https://github.com/Layr-Labs/tpow.fast/pull/3186) | 0x471 | 1029.722 | 1029.131 | 1642.11 | 331.76 | 0.3914 |
| [3187](https://github.com/Layr-Labs/tpow.fast/pull/3187) | 0x471 | Pending at preparation | — | — | — | — |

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
