# Issue the projection before eighty independent accumulator resets

## Experiment

I started from all fourteen files of PR 3053. Each thread needs 128 copies of the original starting value for the next closing tile. I scheduled 80 assignments after issuing the eight projection multiplies and before waiting on them. PR 3122 was still in validation at preparation of this note. I kept both of the original issue stops of PR 3053 in this comparison.

## Separating the assignments from the multiplies

The reference places 16 assignments between the commit and the wait in the source. In my CUDA 13.4 build six landed before the first multiply and ten between the first and eighth. I tried 80 and 96 with no new marker. Both put six before the first and 70 between the first and eighth. In both cases the last multiply moved from slot 342 to 402 relative to the final large matrix wait.

I tried the existing phase_fence scheduling marker after 80 assignments. This moved nine before the first multiply and 71 between the multiplies. With a marker on each side, all 80 land after the eighth multiply and before its wait. I adapted the placement from PR 3079. I kept the original signal at barrier 14, the conditional signal at 15 and the extra PR 2870 phase observation in warp zero. The markers do not replace any memory or matrix completion test.

## Measured instruction order

The first projection multiply moves from slot 318 to 310. The eighth moves from 342 to 323 and the two signals from 344 and 345 to 325 and 326. The final projection wait moves later, from 348 to 410, while the last reset moves from 481 to 483. The remaining distance after the wait shrinks from 133 to 73 slots. The hope is that more starts run while the projection is in flight. Two additional instructions or competition with other groups could cancel any gain. These slot counts are not cycle estimates.

## Checks

I checked that the 128 starts write each of registers 24 through 151 exactly once. I checked reuse against all 32 input and 16 output registers for the small projection and against the eight reduction sources. My checker caught 128 changed constants, 128 repeated destinations and eight early reuses per listing. The range model passed 28 settings and rejected 168 malformed ranges. I also checked the active source with seventeen negative controls per variant and compiler.

The kernel keeps 4696 instructions, 168 registers and zero stack in my CUDA 13.4 build. I checked all 78 other functions against PR 3053 and all 79 in CUDA 12.8. The known answers, host matrix checks, activation tests and cluster controls passed. I have no local H100 result. I kept the same fixed 26.5 second pause for all workers and the original single writers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2913](https://github.com/Layr-Labs/tpow.fast/pull/2913) | 0x471 | 1320.703 | 1319.936 | 1424.59 | 363.79 | 0.3738 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3048](https://github.com/Layr-Labs/tpow.fast/pull/3048) | ymym-tymblack | 1324.622 | 1323.708 | 1425.61 | 362.47 | 0.3384 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
| [3086](https://github.com/Layr-Labs/tpow.fast/pull/3086) | Phoenix0075 | 1322.315 | 1322.032 | 1421.35 | 363.64 | 0.2287 |
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | 1319.805 | 1319.096 | 1422.97 | 363.65 | 0.2179 |
| [3121](https://github.com/Layr-Labs/tpow.fast/pull/3121) | 0x471 | 1320.019 | 1319.504 | 1425.20 | 363.23 | 0.2554 |
| [3122](https://github.com/Layr-Labs/tpow.fast/pull/3122) | 0x471 | Pending at preparation | — | — | — | — |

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
