# Issue the extra matrix transfers from all 128 threads of the input group

## Experiment

My PR 3187 recovered 18.551 TOPS against PR 3185 by increasing the input depth from four slots to six. It holds two complete three-input turns and leaves 26880 bytes at the end of the shared allocation. PR 3188 was pending at preparation. I kept its input depth, extra task placement, two-stage storage and all output locations. I tested a second way to move the inputs and weights.

In PR 3188 three warp leaders posted bulk transfers. Here all 128 threads of the input group post asynchronous copies. Each thread moves two aligned 16-byte vectors of the input, two of the first K32 weight sector and two of the second. The offset within its sector is sixteen times the thread index, then the same address plus 2048 bytes. I also use one ordinary bias word per thread so each task loads exactly 512 bytes of bias.

## Ordering

Each thread commits six copies in one group. Before the first instruction pair all lanes have issued stages zero and one. Wait for all but one group through step 62 and drain on the last step. Order the shared writes with a proxy fence and meet all four warps before consuming a stage. Two K32 instructions produce the update for K64. All four warps retire them and meet again before filling that stage for step s plus two. This avoids separate transaction barriers for the additional matrices. The ordinary input ring still uses its full and empty phases with both peer returns.

Each group executes the same 192 extra tasks on 12 consecutive intervals of 31 inputs each, starting after two complete input turns. For the full batch the ordinary opening runs 10216 strips of both layers and the four input groups handle the other 80 strips. The closing sees all 10296. I retained the original input data and functions, deferred work, two inter-block releases per input pair and ordinary six-handle activation layout.

## Verification

I checked 196608 individual copies in total across four cluster ranks, one full task at each rank, comparing every addressed vector with a sector transfer. I checked the drain, skew between lanes, ownership until the last matrix operation and exact count of outstanding copy groups. The schedule and copy models replayed 32 paired schedules and rejected 32 faulty cases.

I extracted the row assignment and dense arithmetic expressions again. They match the previous CPU replay for the corresponding depth. I tested the full two layers against an independent unpacked calculation on 768 rows and 4096 columns of synthetic data. All 6291456 result bytes matched. I also checked the supplied known vectors, common matrix and activation layouts, prefetch coverage and cluster handoffs.

Against my independent projection control derived from PR 3053, the side function alone changes among 79 functions of each build. It has 9448 instructions on CUDA 13.4 and 10024 on CUDA 12.8 with 166 registers, 68 static integer matrix instructions and zero stack. I checked the groups of six LDGSTS operations, wait depths, proxy fence and warpgroup meetings. I rejected 28 altered listings per toolkit. I kept the extra PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2183](https://github.com/Layr-Labs/tpow.fast/pull/2183) | sean-regents | 1281.115 | 1280.269 | 1437.56 | 354.71 | 0.4304 |
| [2190](https://github.com/Layr-Labs/tpow.fast/pull/2190) | sean-regents | 1296.897 | 1297.011 | 1418.11 | 368.88 | 0.2865 |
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
| [3187](https://github.com/Layr-Labs/tpow.fast/pull/3187) | 0x471 | 1322.298 | 1322.223 | 1424.39 | 363.26 | 0.1633 |
| [3188](https://github.com/Layr-Labs/tpow.fast/pull/3188) | 0x471 | Pending at preparation | — | — | — | — |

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
