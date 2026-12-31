# Reset each accumulator group before its compiler marker

Only tpow_solver.cu differs among the fourteen implementation files of my PR 3230. I inserted the first seven groups of 16 resets immediately after each corresponding conversion in both regular opening loops. That puts them before the compiler markers in the order of the parts. The last group comes after S6 S7 but before W0. I kept all seven markers of PR 1928 and the part definitions credited to LotorSec in the source.

I tried both ways of ordering the last reset and the check. The reduced PTX screen and full CUDA 13.4 compilation gave identical machine instructions including scheduling bits in the regular opening function for each variant. The ranked sources use the original CUDA parts. In the first and second layers I counted the encoded stalls after the final dependency wait through the branch back to the main loop, charging at least one per instruction. With 112 resets before the check the sums are 553 and 574. With all 128 before it I get 541 and 560, against 567 and 600 for PR 3230. These are static counts. They omit the effects of alternate paths, warp overlap, operand delays and arrival times.

I chose the second option. Its last resets are four and six slots earlier and it has no assignments to issue after the readiness test. The main risk is the last store. Its instruction position from the dependency wait rises from 347 to 396 and from 350 to 399. If the stores hold up the next reader, a shorter path after the test might be of no use.

I tested the table of parts and the compiled program separately. Each sum must be read before its reset. I traced all 128 output bytes in each loop through the multiplications and packing instructions to the eight stores. For every loop the test rejected 392 separate instruction omissions and eight incorrect source registers. The schedule checker rejected 80 invalid edits in each build. Both loops passed on CUDA 13.4 and 12.8 in the control and both variants. Only the regular opening kernel differs among 79 functions checked for each toolkit. Its length stays at 4096 instructions, 167 registers and zero stack on CUDA 13.4. The fallback keeps 4488 instructions, 168 registers and a 32 byte stack.

The single writers, phase observation, distance setup and all 32 bias pairs remain as in PR 3230. The host fixtures, distance, activation and prefetch replays passed. The fixed delay in every worker remains 26.5 seconds before CUDA. I had no local H100 for timing.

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
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3139](https://github.com/Layr-Labs/tpow.fast/pull/3139) | 0x471 | 1322.651 | 1321.998 | 1424.80 | 362.98 | 0.2248 |
| [3141](https://github.com/Layr-Labs/tpow.fast/pull/3141) | 0x471 | 1323.508 | 1323.023 | 1424.39 | 362.84 | 0.3167 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3308](https://github.com/Layr-Labs/tpow.fast/pull/3308) | ymym-tymblack | 1324.038 | 1323.420 | 1421.55 | 363.11 | 0.2730 |
| [3311](https://github.com/Layr-Labs/tpow.fast/pull/3311) | 0x471 | 1325.131 | 1324.921 | 1426.22 | 362.35 | 0.2009 |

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
