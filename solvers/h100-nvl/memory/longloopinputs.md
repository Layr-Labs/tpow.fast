# Read both opening inputs at default priority with the six step loop

Only tpow_solver.cu differs among the fourteen implementation files of my PR 3317. I kept the two six step passes in layer one and used the default eviction policy for both opening input maps on the regular square under CUDA 13. The first loads three 4 KiB sectors and the second uses the two row maps for the output of layer one. These are the two changes in my PR 3314. The aim is to see whether the earlier or later issue time with a different loop body affects the value of the hints. I left the weights and the closing requests alone.

I checked the alternative with both closing changes from PR 3318. The opening function is identical between my two builds. It has 4656 instructions instead of 4680 on CUDA 13.4. The middle loop spans in layers one and two remain 869 and 284 plus 263. The closing function drops from 4680 to 4648 in the alternative only. The changed functions use 168 registers with zero stack. In this submission, all 78 other functions match PR 3317. All 79 match on CUDA 12.8.

I replayed 3072 sectors for the opening inputs and 5271552 requests for the alternative closing path with synthetic page bits. The opening checks cover 12582912 bytes across four row groups, both visit parities, sixteen channel pairs and four issuing columns. In the closing check I used the full 10296 visits along with the panel shift between consecutive visits in the short ring. The optimized and sanitized host tests passed. I kept the original closing calls because PR 3318 had a lower median and a lower final three mean than PR 3314. Three of the starts were warmer in that comparison so the effect of those two hints alone is uncertain. I rejected twenty incorrect edits in the closing test. Phase and schedule checks, the bias fixture and the single writer checks passed. There was no local H100 for timing. The fixed 26.5 second wait before CUDA is the same in every worker.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3314](https://github.com/Layr-Labs/tpow.fast/pull/3314) | 0x471 | 1325.187 | 1325.236 | 1425.61 | 362.59 | 0.1278 |
| [3317](https://github.com/Layr-Labs/tpow.fast/pull/3317) | 0x471 | 1325.745 | 1325.333 | 1426.22 | 362.42 | 0.2152 |
| [3318](https://github.com/Layr-Labs/tpow.fast/pull/3318) | 0x471 | 1324.499 | 1324.452 | 1420.07 | 365.57 | 0.2388 |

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
