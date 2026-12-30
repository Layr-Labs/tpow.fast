# Return the first activation buffer after the tenth matrix batch is issued

## Experiment

I used PR 3053 with independent 8 KiB projection weight requests. This control has the same 79 local CUDA 13.4 functions as PR 3022 and keeps the allocation order of PR 3053. My PR 3174 tests a related change in the closing kernel and was still validating at preparation. This version starts from the control and changes only the opening kernel.

The first layer writes two panels for each of sixteen input steps of the second layer. The next visit can reuse storage for the first ten steps. The elected lane of warp zero used a separate observation of the step 9 transfer during step 8. It then returned the storage and went through the ordinary wait for step 9 with the rest of the block. Step numbers count from zero.

I kept the ordinary wait. I put the same release after issuing the eight integer matrix instructions of step 9. I wanted to eliminate the separate observation and give the request for step 10 a chance to start sooner. The release can overlap the matrix work already issued. The first layer may instead have to wait longer for storage.

## Checks

The two visits start at pair 6 and pair 0 of each set of 22. Pairs 6 through 15 are common to both visits. On even visits the first ten reads take local pairs 0 through 9. On odd visits they take local pairs 6 through 15. The final read of this set uses slot one at phase zero. The ordinary wait for step 9 observes exactly that slot and phase, before the release by the same lane. The next reuse of that slot is step 11. The writer still requires 48 producer and 16 reader contributions. Step 10 uses the current visit and requires no later publication.

I replayed 10296 regular visits using the schedule header and checked the logical pair indices. The test accounted for 1317888 panel reads and 823600 overwrites of overlapping panels. I checked six forced errors under optimized and sanitizer builds. I also checked ordering through the paired returns in the two, eight and sixteen block shapes. A deliberate dependency of step 10 on the next visit produces a cycle in the model.

I compiled a version with the release just before the matrix batch and the version here just after. Across both toolkits the former has zero integer matrix instructions between the observed phase and the release in each affected listing. This version has eight. I checked the step test, the phase check, the branch on its predicate and the memory barriers ahead of the addition. The checks detected sixteen forced instruction changes per affected listing here.

The three affected CUDA 13.4 functions have 4088, 2024 and 8752 static instructions including padding, down from 4096, 2040 and 8760. Register counts remain 167, 160 and 168 with zero stack. On CUDA 12.8 the counts go from 4488, 2192 and 9328 to 4480, 2184 and 9320. The regular square keeps its 32 byte frame on that toolkit. Each affected listing has three fewer static phase checks. The other 76 functions match the control.

I reversed the preprocessed changes and checked the host vectors, matrix and activation addresses, prefetch coverage and cluster handoffs. I have no local H100 timing. The extra observation from PR 2870 in the elected lane of warp zero in the closing kernel remains in place. Every worker retains the fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2219](https://github.com/Layr-Labs/tpow.fast/pull/2219) | AbdulRashidReshamwala | 1311.590 | 1311.784 | 1415.68 | 366.40 | 0.1906 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3171](https://github.com/Layr-Labs/tpow.fast/pull/3171) | 0x471 | 1322.743 | 1322.526 | 1425.00 | 363.11 | 0.2202 |
| [3174](https://github.com/Layr-Labs/tpow.fast/pull/3174) | 0x471 | Pending at preparation | — | — | — | — |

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
