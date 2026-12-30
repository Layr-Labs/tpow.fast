# Pair an uninterrupted opening with the shared projection transfer

## Experiment

Starting directly from my PR 3135, I removed the seven B0 scheduling markers in each of the two regular roles in the opening kernel. There are no other changes to those fourteen files. My PR 3139 also removes those markers, but it uses the original vote schedule of PR 3053 and independent weight loads. It was still in validation at preparation of this note.

## Why this combination

I verified PR 3135 against PR 3137 in the published files. The only implementation difference between them is how the blocks fetch the projection weights. On the schedule in PR 3135 the sender on row zero waits for the four blocks of its column. In PR 3137 each block starts its own request. The independent version lost on all five trials, with the same five starting temperatures. It scored 1323.501 instead of 1323.909 and its last three averaged 1322.883 instead of 1323.488. This result is modest but makes the shared transfer a useful control for the new opening schedule.

The B0 markers in the first two layers emit performance events after each of the first seven groups of 16 results per thread. The solver consumes no event counts. I removed the marker instructions to give the compiler more freedom to calculate and pack outputs. The actual shared-memory readiness tests stay in place, including the first stage of a new tile when it is present. The change leaves the scheduled operations in their original relative order in the source.

## Evidence and risk

I matched all four source schedules with the definitions of PR 1928 in the 218 scored submissions from PR 2909 through PR 3133. I also compared all 128 ways of retaining a subset of the seven existing markers in an isolated CUDA 13.4 kernel. I used the original large opening kernel for the control. Its instructions matched the complete build byte for byte. I made the same comparison for five alternatives. All matched, including the event-free case.

The event-free schedule does not minimize every static measure. I found a shorter total of encoded delays with one event after A3 and an earlier store on the same measure with one after A1. Without any of the seven markers the compiler reduces the instruction count, and this is a direct test of the same output order as PR 3139 on a different closing kernel. An unfavorable allocation of registers or more contention between groups could still cost throughput.

## Verification

I restored the two removed sets of markers in the preprocessed device code of both toolkits and checked the result against the complete parent. I checked the order of every use, bias pair, result and accumulator start. Each output store requires both calculations for its pair. The register checks tracked 128 independent output labels through the packed intermediate words and every store. All 385 single-instruction deletions and eight incorrect store register groups failed the check.

In CUDA 13.4 the large opening loop drops from 1813 to 1804 instructions and its kernel from 4096 to 4080. The final store moves from slot 350 to 307 after the last matrix wait, with 167 registers and zero stack bytes. CUDA 12.8 shortens the loop from 2066 to 2057 with the original 168 registers and 32 stack bytes. All 78 other device functions match PR 3135 on each toolkit.

The host matrix, known answers and cluster checks passed. The extra phase observation remains in warp zero on the twelve ranks outside column three. The single writers and the fixed 26.5 second initialization wait in every worker are unchanged. Only the ranked runs can measure throughput here.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1830](https://github.com/Layr-Labs/tpow.fast/pull/1830) | 0x471 | 1308.256 | 1308.637 | 1411.64 | 366.65 | 0.2059 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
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
| [3123](https://github.com/Layr-Labs/tpow.fast/pull/3123) | 0x471 | 1322.470 | 1321.777 | 1421.15 | 362.89 | 0.2693 |
| [3135](https://github.com/Layr-Labs/tpow.fast/pull/3135) | 0x471 | 1323.909 | 1323.488 | 1423.78 | 362.15 | 0.2843 |
| [3137](https://github.com/Layr-Labs/tpow.fast/pull/3137) | 0x471 | 1323.501 | 1322.883 | 1423.38 | 362.95 | 0.2877 |
| [3139](https://github.com/Layr-Labs/tpow.fast/pull/3139) | 0x471 | Pending at preparation | — | — | — | — |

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
