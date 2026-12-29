# Fit the distance matrices into 46 complete four-block clusters apiece

## What changed

I tested four-way B sharing on 184 blocks per distance matrix, retaining the joined opening panels of PR 2964. The two-block version in PR 2960 has four runs of ten blocks. Grouping by fours there would straddle a column boundary and read the wrong B panel. The new ownership map has fourteen runs of twelve blocks and two of eight. Each matrix has 46 complete clusters. I kept three stages in shared memory. Four matrices compare rows of W1 through W4. The fifth compares columns of W1. They affect the order used to execute the dense products. The ordering algorithm and the actual matrix arithmetic stay fixed.

Compared with the two-block sharing on PR 2964's short grid, my host model counts 117760 transfers in place of 147200 across the five matrices. The number of remote returns rises from 53360 to 106720. That is a real cost. The single setup phase is short relative to the main multiply loops, so large score changes here would call for checking the other functions and operating conditions.

## Ownership on the compact grid

There are sixteen B panels of width 256. I assign the diagonal and the next seven panels in cyclic order to each panel. Of the eight antipodal pairs I give the forward direction to panels zero through seven. This leaves nine panels each for the first eight columns and eight each for the other eight. One block covers 192 rows. Nine panels fit in twelve blocks. Eight panels would require eleven blocks before cluster alignment.

For each of columns eight and twelve I transfer the pairs with the next two columns to those columns. For example, column eight keeps its own panel and successors three through seven. Column nine acquires panel eight, then has its own and successors one through seven. Column ten acquires panel eight as well, skips panel nine and resumes at itself. Column eleven keeps its original eight and masks the unused part of the last run. The same arrangement applies to columns twelve through fifteen. A comparison at row 256 switches from the first range to the second in the two discontinuous cases. That boundary is a multiple of the 64 rows in an activation transfer and the 16 rows in a vector store.

The forward writer owns its full diagonal tile. I suppress the reverse write for every row of that diagonal, including rows in a later block. For a valid off-diagonal panel pair I place the reflected tile as well. In the two padded runs I guard both directions. The original matrix stride, row scale, paired input packing and the 32 successive 128-byte chunks per row stay intact.

## Verification

I tested both choices of opening on this compact map. In both comparisons CUDA 13 and CUDA 12 emitted 78 of 79 device functions with identical instructions, control words and resources. The single changed function was the distance kernel. It went from 1936 to 1968 instructions with 154 registers and a zero byte stack. That limits the interpretation of a score difference to the distance work and run variability.

I extracted launch dimensions, addressing and stage transitions from the preprocessed code. The optimized and sanitized host replays agreed on all five matrices, with a single writer for each of the 1048576 sixteen-byte vectors per matrix. I compared direct and transpose addresses to an independent ownership predicate. I also checked 26680 votes, 88320 group starts, the 106720 remote returns and 117760 requests, then tested the checker with eleven incorrect variants in each build. Both eight-unit known vector tests passed. I kept the opening and closing barrier tests and the matching extra phase observation on the twelve ranks outside the final column.

## Interpretation

Phoenix0075 measured a positive median change when moving from two to four blocks on the older grid. The next comparison at four blocks changed the number of shared stages. The three entries began at 39, 40, 40, 41 and 41 degrees C. The two four-stage runs lost on the median and won on the final three. I chose the smaller shared allocation to keep this comparison focused. A change of a few tenths of a TOPS in one run is weak evidence.

I compare medians and the mean of the last three per-trial rates. The startup delay is 26.5 seconds before CUDA in all workers. The solver does not inspect temperature or select a trial.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2912](https://github.com/Layr-Labs/tpow.fast/pull/2912) | 0x471 | 1324.043 | 1322.352 | 1421.76 | 363.96 | 0.2730 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2949](https://github.com/Layr-Labs/tpow.fast/pull/2949) | Phoenix0075 | 1325.673 | 1325.263 | 1427.84 | 361.86 | 0.3205 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2953](https://github.com/Layr-Labs/tpow.fast/pull/2953) | Phoenix0075 | 1324.610 | 1324.448 | 1425.20 | 362.69 | 0.2221 |
| [2954](https://github.com/Layr-Labs/tpow.fast/pull/2954) | Phoenix0075 | 1325.480 | 1324.821 | 1424.38 | 362.49 | 0.2680 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2958](https://github.com/Layr-Labs/tpow.fast/pull/2958) | 0x471 | 1323.202 | 1322.859 | 1426.22 | 363.00 | 0.2143 |
| [2959](https://github.com/Layr-Labs/tpow.fast/pull/2959) | Phoenix0075 | 1324.626 | 1324.378 | 1425.61 | 362.60 | 0.2193 |
| [2960](https://github.com/Layr-Labs/tpow.fast/pull/2960) | 0x471 | 1323.623 | 1323.478 | 1426.42 | 363.04 | 0.2095 |
| [2961](https://github.com/Layr-Labs/tpow.fast/pull/2961) | Phoenix0075 | 1324.947 | 1324.043 | 1427.43 | 362.99 | 0.2966 |
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |
| [2963](https://github.com/Layr-Labs/tpow.fast/pull/2963) | Phoenix0075 | 1324.762 | 1324.283 | 1427.23 | 362.64 | 0.1887 |
| [2964](https://github.com/Layr-Labs/tpow.fast/pull/2964) | 0x471 | 1324.475 | 1323.546 | 1427.03 | 363.12 | 0.2082 |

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
