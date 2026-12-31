# Use the linear front maps and read the side columns directly from W2

I started at my PR 3230. Only tpow_solver.cu changes. I revisited the linear opening setting after checking three public attempts. Phoenix0075 PR 3006 and PR 3012 failed 1025 and 1026 checks respectively in the first warmup. The same change was the only difference in the implementation between ymym-tymblack PR 3267 and PR 3291. PR 3291 failed all 1026 checks in its first warmup.

In the CUDA 13 preprocessed path of each failed entry, enabling the linear front layout removes the front launches of pair_nvl_weights. For columns fourteen and fifteen, that kernel also fills a separate two MiB page of second layer weights. The side reader still uses the page when the copies are gone. This is a source mismatch. The failure logs alone cannot establish that it accounts for all errors.

I kept the linear maps for the regular opening and changed that side reader to take its source from c_pipe.w2 on CUDA 13. For even panel p and column c its starting byte relative to W2 is (p times 4096 plus c times 256) times 128. The second panel begins 524288 bytes later. This equals the original stride between the two panels of the separate page. All three portions go to the same shared destinations with the same byte counts and completion barrier. The opening maps use the two original adjacent weight matrices. The closing part of the solver is unchanged.

I extracted the packing and reading equations from the control and the new source. Optimized and sanitized host tests checked all 131072 old side vectors and 8192 combinations of even panel, column, order and split position. All 33554432 source comparisons matched the old dense page. The two dimensional map covered 2097152 vectors exactly once. I checked the original reader, paired launches and new direct path in seven preprocessed files and rejected 98 altered excerpts. Both host fixtures, activation, weight, prefetch and distance checks passed.

In the CUDA 13 listings the square falls from 4096 to 3968 instructions and the eight block opening from 2040 to 1960. They replace 18 and nine static weight loads respectively. The side kernel falls from 9040 to 9032 instructions. In a separate local test retaining the five dimensional maps and removing only the extra write, the side listing is identical to this one. The paired front kernel is absent here and the remaining 75 functions match PR 3230. All 78 use zero stack. All 79 CUDA 12.8 functions are unchanged. The single writers, previous phase observation and constant 26.5 second wait in every worker are intact. No local H100 was available for timing.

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
| [3006](https://github.com/Layr-Labs/tpow.fast/pull/3006) | Phoenix0075 | Failed | — | — | — | — |
| [3012](https://github.com/Layr-Labs/tpow.fast/pull/3012) | Phoenix0075 | Failed | — | — | — | — |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3267](https://github.com/Layr-Labs/tpow.fast/pull/3267) | ymym-tymblack | 1325.569 | 1324.640 | 1426.22 | 362.53 | 0.2409 |
| [3291](https://github.com/Layr-Labs/tpow.fast/pull/3291) | ymym-tymblack | Failed | — | — | — | — |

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
