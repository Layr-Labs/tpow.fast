# Prefetch the next third layer input within each page-selection word

The existing third layer groups each four demand loads with hints for steps one through three within the group. That leaves the input of step zero at a strip boundary. My earlier local build used a one-bit address change for the second strip within a page and a full address recomputation for every successor. The full recomputation grew an eight-byte stack on CUDA 13.4. This experiment handles changes of page using only the difference between adjacent page selections.

Step fourteen and the next step zero use the same pair of panels for a regular square. The same row and half-panel index therefore carry over. The next 1 MiB segment advances by 8192 lines of 128 bytes. Only one parity bit of the offset can change. That bit lies at line bit five and cannot change on the first half of a page. I skip the boundary between two consecutive groups of 64 strips. Within a group a single 32-bit word holds both selection bits. I shift it once to the current pair, compare the low two bits and apply the result only on odd strips.

I use only the sixteen blocks of the first regular third-layer cluster for these optional hints. The successor must exist. One hint covers three sectors of 4096 bytes on the three handles. For 9989 visits of a complete regular group this issues 157,312 hints covering 471,936 sectors at 9832 of 9988 turns. I leave all mandatory transfers, prior groups of hints, matrix operations and counter updates in place.

I compiled the predicate, row and column functions, the panel transfer and the new address expression into a host check. At each visit through the 10296-visit limit I compared the result with a fresh calculation of the next demand address and an independent field-by-field calculation of its three sectors. I checked shortened runs at every endpoint. I tested all four choices of adjacent page bits at each eligible page change and both legal values within a page. The optimized and sanitized builds checked 1,945,920 sector addresses each. Twelve deliberate errors were rejected.

Only the regular closing square changes among 79 CUDA 13.4 functions against my independent projection control based on PR 3053. Its third-layer loop grows from 1984 to 2001 instructions and its fourth-layer loop remains at 1956. It uses 168 registers and no stack. All CUDA 12.8 functions matched. My comparison with a second lookup to include the final 156 turns still used a local load and store. I left it offline.

I retained PR 2870's phase check on the twelve ranks outside column three, the single-writer distance tables and the fixed 26.5-second wait before CUDA startup for every worker. I have no local H100 result.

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
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3078](https://github.com/Layr-Labs/tpow.fast/pull/3078) | 0x471 | 1321.685 | 1320.826 | 1419.66 | 363.75 | 0.2673 |
| [3090](https://github.com/Layr-Labs/tpow.fast/pull/3090) | 0x471 | 1321.162 | 1320.728 | 1420.95 | 363.35 | 0.2672 |
| [3092](https://github.com/Layr-Labs/tpow.fast/pull/3092) | 0x471 | 1321.812 | 1320.828 | 1419.73 | 363.60 | 0.2826 |
| [3106](https://github.com/Layr-Labs/tpow.fast/pull/3106) | 0x471 | 1321.927 | 1321.128 | 1423.38 | 363.40 | 0.2525 |
| [3196](https://github.com/Layr-Labs/tpow.fast/pull/3196) | 0x471 | 1322.385 | 1321.808 | 1422.12 | 362.81 | 0.4083 |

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
