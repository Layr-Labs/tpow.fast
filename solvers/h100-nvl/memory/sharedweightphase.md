# Share the lookup between the input and the weights

## Experiment

PR 3110 moved the sector computation for the regular first and second layer input reads to a host table filled after placement. That left the same elected lane computing the weight phase, panel number and column bits in the loop. The weight phase is known at placement too. The full logical column is assigned on the GPU, so I left that part in the kernel.

I tested two widths. In the first version I reserved the high bit of the 16 bit sector for the weight phase. In the second I used a 32 bit word and added the panel with the row parity already included. I chose the second version. It occupies 4096 bytes across the two layers, sixteen ranks, two visit parities and sixteen steps.

The host obtains the panel from the original transfer schedule with zero rotation. This is the panel before the first layer reverses its input sweeps. The measured weight phase contributes bit fifteen. The low row bit selects the weight panel within the pair. I stored this selection and the panel starting at bit 26. Shifting right 24 puts them in place in the fifth coordinate of the weight transfer. The elected lane adds only the high column bit there. It still combines the column parity and layer choice with the stored phase to form the second coordinate. The sector lookup uses only the low fifteen bits. The largest observed input sector in the exhaustive placement check was 6771. Both sector values are range checked before publication.

## Transfer conditions

The lookup is in the common issue step of the regular four by four opening clusters. The existing reuse and issuer predicates decide separately whether an input or a weight moves. I left the two column and supplementary roles on the old formulas. The packed weight layout, transaction bytes, masks and destinations are unchanged.

## Measurements from the local builds

For CUDA 13.4 the 80 multiply loop goes from 1768 instructions in PR 3110 to 1716. The 48 multiply loop goes from 1347 to 1319. The regular kernel goes from 4000 to 3920 and keeps 167 registers with zero stack. The larger loop has two extra branches. For CUDA 12.8 the loops fall from 2033 and 1465 to 1980 and 1440. Stack use falls from 40 to 24 bytes, with three local loads and one local store in the larger loop instead of seven and four. Against PR 3053, 77 functions match exactly and the row packing kernel changes only two addresses by the size of the new table.

I replayed 8388608 input entries per width over all 8192 combinations of the thirteen page bits. I checked 58720256 input lookups and as many five dimensional weight coordinate tuples including the skipped cases, using seven physical cluster prefixes. Separately I checked all 65536 possible weight phase masks for every pair and both row parities. The tests detected 37 deliberate errors per width. The optimized and sanitizer versions agree. Both standard eight unit host tests passed. I have no local H100 result.

I kept the same fixed 26.5 second pause for all workers, all signed products, the single writers, and the extra fourth layer phase observation from PR 2870.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3100](https://github.com/Layr-Labs/tpow.fast/pull/3100) | 0x471 | 1320.882 | 1320.120 | 1421.76 | 363.27 | 0.3267 |
| [3102](https://github.com/Layr-Labs/tpow.fast/pull/3102) | 0x471 | 1320.462 | 1320.003 | 1422.16 | 363.07 | 0.3246 |
| [3104](https://github.com/Layr-Labs/tpow.fast/pull/3104) | 0x471 | 1321.661 | 1321.043 | 1421.35 | 363.27 | 0.1999 |
| [3108](https://github.com/Layr-Labs/tpow.fast/pull/3108) | 0x471 | 1321.951 | 1321.155 | 1422.97 | 363.14 | 0.2687 |
| [3110](https://github.com/Layr-Labs/tpow.fast/pull/3110) | 0x471 | 1322.668 | 1321.672 | 1423.38 | 363.21 | 0.2180 |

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
