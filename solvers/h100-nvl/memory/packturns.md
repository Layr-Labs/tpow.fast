# Release both issue gates while packing the projection

## Experiment

I started from all fourteen implementation files of PR 3053. I changed when two groups of 128 threads signal that a neighbour can issue the rest of a large matrix operation. This test concerns the regular fourth layer on CUDA 13. PR 3117 was still in validation at preparation of this note. I compared the compiled schedules, keeping the full projection in one batch here.

## The two signals

Group two arrives at barrier 14 on every regular visit. Group one waits on it after six of its eight large operations in step 15. Group one arrives at barrier 15 if there is another visit. Group two waits on that after its first four large operations in step zero of the next visit. The groups alternate. Group one must have passed 14 before sending 15. Group two must have passed that 15 before it sends its next 14. The last visit finishes with a signal on 14 only.

The two arrivals normally follow the commit of all eight small projection multiplies. I moved them next to the packing of the second input and passed its last word to a warp synchronization instruction. All threads of a warp take the same path. Each signal continues to use the original 256 thread barrier. I left the shared stage release after the full projection wait. The shared tile is protected separately from these issue signals. I kept the extra phase observation from PR 2870 in warp zero.

## Instruction evidence

I counted from the last large matrix dependency wait. In CUDA 13.4 the two arrivals move from positions 344 and 345 to 61 and 63. The first projection multiply moves from 318 to 331, the eighth from 342 to 348 and the final wait from 348 to 350. The other build waits for the eighth input before signaling and arrives at 215 and 217. Giving the other groups a longer time to issue work could help or create more contention. I need timing to determine the effect.

Without the new warp synchronization I saw two divergence branches beside these signals and 4736 instructions in the kernel. With it the normal conditional branches remain and the count returns to 4696. I also compiled a variant with explicit predicates. That kept the branches and delayed the final wait another three slots, so I held that version back.

## Checks

I replayed 393216 lane cases for each position, including both parities, a last visit and visits with a successor. Each replay checked 50331648 bytes and rejected 33 injected errors. I checked the gate IDs, membership, input order, packed bytes, the single commit and final wait. The host tests, optimized checks and sanitizer builds passed. My CUDA 13.4 build kept 168 registers and zero stack in the closing kernel. The other 78 functions match PR 3053 and all 79 match in CUDA 12.8. I have no local H100 result. I kept the same fixed 26.5 second pause for all workers and the original single writers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2157](https://github.com/Layr-Labs/tpow.fast/pull/2157) | 0x471 | 1314.675 | 1314.253 | 1418.92 | 365.00 | 0.1389 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2872](https://github.com/Layr-Labs/tpow.fast/pull/2872) | 0x471 | 1321.292 | 1320.360 | 1421.35 | 363.78 | 0.3167 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3115](https://github.com/Layr-Labs/tpow.fast/pull/3115) | 0x471 | 1320.887 | 1320.013 | 1424.59 | 363.78 | 0.2471 |
| [3117](https://github.com/Layr-Labs/tpow.fast/pull/3117) | 0x471 | Pending at preparation | — | — | — | — |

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
