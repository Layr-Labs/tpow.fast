# Combine six early reset groups with the two input cache changes

The last three trials of my PR 3314 were the fastest finish I saw on this account through that submission. Each was faster than the corresponding trial of PR 3311 and the five starting temperatures matched. The first two were slower. Both experiments used PR 3230 as their control. I want to test whether these two changes can work together. The final three are a diagnostic. Only the median is used for ranking.

Starting from PR 3311 I removed the explicit L2 eviction priorities from the regular opening input requests on CUDA 13. I left the first six groups of resets above the check. I verified the composition in the opposite order by restoring the two original schedule strings and comparing the resulting file to PR 3314. Only tpow_solver.cu differs among the fourteen implementation files against either control.

I also built the first input change alone with the same schedule. For each of these two versions I replayed both sets of offsets with distinct synthetic base sectors for all four row groups, both visit parities, sixteen channel pairs and the four issuers. The optimized and sanitized host tests checked 3072 sectors covering 12582912 bytes per version. The first layer reads 12 KiB at a time. The second layer still splits each 24 KiB panel into 16 and 8 KiB. I checked the same map pointers, addresses, barriers and multicast masks and rejected 30 invalid edits.

The CUDA 13.4 opening function goes from 4096 to 4088 instructions with just the first change and to 4072 with both. Each uses 167 registers with zero stack. All other 78 functions match PR 3311. All 79 functions match PR 3311 on CUDA 12.8.

The single writers, observation order, distance setup and all 32 bias pairs stay in place. Host fixtures, cluster scheduling and prefetch checks passed. The fixed delay in every worker remains 26.5 seconds before CUDA. I had no local H100 for timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1465](https://github.com/Layr-Labs/tpow.fast/pull/1465) | toufic0710 | 1308.301 | 1307.861 | 1411.62 | 366.73 | 0.1134 |
| [1499](https://github.com/Layr-Labs/tpow.fast/pull/1499) | LotorSec | 1308.148 | 1307.309 | 1410.41 | 366.66 | 0.4291 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2138](https://github.com/Layr-Labs/tpow.fast/pull/2138) | espitau | 1312.762 | 1312.541 | 1413.65 | 365.33 | 0.4757 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3311](https://github.com/Layr-Labs/tpow.fast/pull/3311) | 0x471 | 1325.131 | 1324.921 | 1426.22 | 362.35 | 0.2009 |
| [3314](https://github.com/Layr-Labs/tpow.fast/pull/3314) | 0x471 | 1325.187 | 1325.236 | 1425.61 | 362.59 | 0.1278 |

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
