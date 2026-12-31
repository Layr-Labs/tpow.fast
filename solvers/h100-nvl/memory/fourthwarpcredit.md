# Return the third layer input from warp three in the closing square

This tests whether the first warp should have to send a credit in the middle of the fourth layer. In the regular closing square I gave that job to warp three. All four warps in group zero work on the same step. The first warp also has the job of issuing requests. Moving the credit could make the wait shorter for the next writer. The extra predicate and the need for the group to retire the matrix operations together could also erase any gain.

I changed one warp test under TPOW_L4_STAGE_INLINE. At step ten one elected lane of threads 96 through 127 now waits for slot one, phase one, then adds a credit to the same address with GPU release ordering. This is the completion for step eleven, the final overlapping read. The separate wait stays ahead of the common matrix wait and the return of the stage in group zero. The normal read of step eleven, the issue of step twelve and the final check in step fourteen all stay in their prior positions. Other shapes retain threads zero through 31 and the supplemental path still skips this credit.

I compared warp one with warp three against my independent projection control. Only the regular closing square changed among 79 functions on each toolkit. Each alternative has 4672 instructions on CUDA 13.4, eight more than the control. CUDA 12.8 has 5016 in each case. The register count stays at 168 throughout. Stack sizes remain zero on 13.4 and eight bytes on 12.8. The mask and compare for warp three select an offset of 96 in both compiled versions. Neither alternative changes the count of 152 static integer matrix instructions or the 128 phase checks.

My model checked the election for every lane and the dependencies around the step eleven release in sixteen blocks. The scheduling check covered 1080 events with 2902 dependencies and rejected four invalid variants. I also checked both input directions over 9989 visits and ran both host fixtures along with the matrix, activation, prefetch and cluster models. A separate replay checked the compiled branch, phase observation and credit sequence. It rejected twelve modified instructions in each candidate listing. I have no local H100 timing.

I retained the PR 2870 phase observation in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [848](https://github.com/Layr-Labs/tpow.fast/pull/848) | dadon | 1292.159 | 1292.890 | 1410.20 | 369.68 | 0.2002 |
| [850](https://github.com/Layr-Labs/tpow.fast/pull/850) | dadon | 1298.799 | 1298.201 | 1403.72 | 368.18 | 0.5662 |
| [1156](https://github.com/Layr-Labs/tpow.fast/pull/1156) | dadon | 1304.511 | 1304.099 | 1410.61 | 367.33 | 0.0986 |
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
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3174](https://github.com/Layr-Labs/tpow.fast/pull/3174) | 0x471 | 1310.118 | 1309.932 | 1432.30 | 365.48 | 0.2619 |
| [3177](https://github.com/Layr-Labs/tpow.fast/pull/3177) | 0x471 | 1322.158 | 1321.814 | 1425.81 | 362.83 | 0.2341 |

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
