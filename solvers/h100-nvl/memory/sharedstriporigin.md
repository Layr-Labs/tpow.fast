# Separate the third layer strip origin from the step

This takes the regular closing kernel of my PR 3279. The issue path now has two pieces of the input address. All sixteen steps of a regular third layer visit share the strip and the row. The even part of the panel number changes with the step and the low bit comes from the block column. I kept the original column and row from the setup word.

First I let the compiler see that the strip is the visit index. I retain the existing compiler constraint on the completed address before waiting for a free slot. For CUDA 13 on the main third layer I form the common line using home_cta with the low bit alone and home_line_at with the current strip. The block selects the same group of pages as before. The adjustment comes from home_cta on the even part of the panel and row zero, combined by exclusive or with the value at panel zero and row zero. This removes any fixed flip before the adjustment reaches the common address.

The page starts on a multiple of 16384 lines. The strip bit, row, low panel bit and other panel bits are disjoint. The location selection at bit five is a parity, so exclusive or combines the two contributions there as well. This calculation changes no source or destination address. I kept the original transfer lengths and slot ownership.

The first version, exposing just the visit index, cut the full listing from 4608 to 4576 instructions. The combined version here uses 4512. The loop with 80 full matrix instructions changes from 1910 to 1803. The second loop keeps 1965. The register count stays at 168 with zero stack. All 43 tensor loads and 126 phase checks remain. The other 78 functions match PR 3279 in CUDA 13 and all 79 match in CUDA 12.8.

Optimized and sanitized host tests checked 10543104 addresses against the old expression and a separate calculation by page and line. They cover all 10296 strip indices, 16 physical ranks, 16 steps and four patterns of page placement bits. Both host fixtures and the weight, activation, prefetch and distance checks passed. I have no local H100 timing. Each worker retains the same fixed wait of 26.5 seconds before CUDA. The single-writer rules and observation of the previous phase remain intact.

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
| [3277](https://github.com/Layr-Labs/tpow.fast/pull/3277) | 0x471 | 1324.725 | 1324.434 | 1423.58 | 362.73 | 0.2590 |
| [3279](https://github.com/Layr-Labs/tpow.fast/pull/3279) | 0x471 | 1324.150 | 1322.975 | 1424.59 | 362.68 | 0.3408 |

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
