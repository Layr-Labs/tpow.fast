# Issue the next activation before the step zero wait

This is a change to the regular second layer on CUDA 13. The main square normally starts the next visit by asking for step one. The wait on step zero sits just before the last 48 new accumulator values are prepared in the previous conversion. I moved the step one request to immediately before that wait. This gives it time to progress while the first input is still in flight. If a reader has not released the previous slot then it can instead delay the conversion.

I kept the same elected lane. It still issues the next step zero during step fifteen. It then observes step fifteen and completes its matrix work before releasing the slot. The first warp joins the other two groups before sending the remote returns. All eight groups of output stores in the conversion stay before the step zero wait. The new request at that point still checks the same empty slot and phase. There is no request beyond the final visit. The current column still retains its last two weight panels for the next visit so returning step one only needs the activation data. The separate wait for step one stays before its matrix operations.

I used the conversion parts credited to LotorSec in the source and kept the order of PR 1928. A first build for layer one added 56 instructions to the repeating region. The same change in layer two added ten and kept the original 167 registers. I then made the distinction between the first visit and all later visits explicit. The first step one request runs after the first step zero wait, ahead of the visit loop. Only the new site before the wait in the conversion can set the flag saying the visit number is positive. That flag keeps the empty slot wait and lets the compiler omit the weight path there. CUDA 12.8 and other shapes retain the old behavior.

The final build takes 1792 instructions in the repeated second layer region compared with 1813 in PR 3230. The number of four dimensional activation load sites stays at ten. The number of five dimensional weight load sites drops from ten to nine. The first layer region grows from 1386 to 1395. The whole kernel grows from 4096 to 4160 with 167 registers and zero stack. All other 78 functions match PR 3230 on CUDA 13 and all 79 match in CUDA 12.8.

The optimized and sanitized host replays agreed on 5063232 stage decisions, including 316320 second requests with retained weights. A separate ordering model checked 720 events across three boundaries and rejected three cycles and three missing dependencies in each schedule. Both host fixtures and the weight, activation, prefetch and distance checks passed. I have no local H100 timing. Each worker retains the same fixed wait of 26.5 seconds before CUDA. The single-writer rules and observation of the previous phase remain intact.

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
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3260](https://github.com/Layr-Labs/tpow.fast/pull/3260) | 0x471 | 1325.313 | 1324.546 | 1428.65 | 361.90 | 0.3151 |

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
