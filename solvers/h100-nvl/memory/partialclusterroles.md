# Complete partial opening cluster assignments in leader order

The opening uses the leaders of seven clusters of sixteen blocks and six clusters of two to report their SM numbers. The startup tables translate those numbers into one-based labels. A zero means the SM has no matching entry in that table. The original code accepted a full permutation of labels. A single missing or duplicate report sent the entire set back to the fixed assignment.

I changed role_by_sm in the opening. The complete permutation case and the static tables are unchanged. When at least half the distinct roles are known, the first leader to report each valid role keeps it. All others receive unused roles in increasing order of leader index. With less information I use the old fixed table. I want to test whether retaining some of the physical placement information helps the locality of the main or side path. It may add instructions without benefit if the hardware always gives complete lists.

I used a mask of the labels reported so far, excluding zero. For leader c, c minus the number of bits in that mask before processing c counts the earlier leaders who need a role. A leader without a role clears that many low set bits from the final missing mask. It takes the lowest remaining bit. The missing set is exactly as large as the set of unassigned leaders. The zero-based result accounts for both the one-based labels and the one-based result of the first-set-bit instruction.

The reports, publication fence, start barrier and lookup of SM numbers have their existing order. All blocks of a cluster use the same leader index. Each invocation sees the same list under the existing publication protocol. The computation maps clusters to a permutation without extra atomics or a second barrier. I did not change the fixed roles in the closing layer.

I extracted the device assignment and tested it against an independent used-label array and linear search on the CPU. I checked every block across 117,649 possible six-label lists and 2,097,152 seven-label lists. These counts include zero and duplicate labels. The six-cluster test checked 1,411,788 block choices. The seven-cluster test checked 234,881,024. All agreed in optimized and sanitized runs. Eight incorrect versions failed the tests. I checked a narrower offline version which only completes a single unambiguous gap as well. This enumeration says nothing about the frequency of incomplete reports on the ranked card.

Against my independent projection control based on PR 3053, the regular and combined side opening functions alone change among 79 per toolkit. CUDA 13.4 emits 4240 and 8848 instructions, with 167 and 168 registers and zero stack. CUDA 12.8 emits 4632 and 9416 instructions with the prior 32-byte regular frame and zero side frame. The static matrix, release and proxy fence counts match.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2455](https://github.com/Layr-Labs/tpow.fast/pull/2455) | akki-rock05 | 1310.804 | 1310.198 | 1405.74 | 366.72 | 0.4810 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2849](https://github.com/Layr-Labs/tpow.fast/pull/2849) | 0x471 | 1319.661 | 1318.604 | 1419.93 | 363.89 | 0.3793 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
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
