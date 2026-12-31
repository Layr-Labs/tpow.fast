# Move the last four bias pairs together with their accumulator updates

I moved the last four bias pairs of the regular fourth layer into the interval between steps thirteen and fourteen. Each pair feeds four words of the accumulator. This tests whether removing four loads from the final conversion matters more than the added work earlier in the tile. The change is active only on the CUDA 13 regular square and uses the independent projection configuration of PR 3053.

First I tested the existing early-bias options 0x40 and 0x80 suggested in PR 1815. Both serialized the entire fourth-layer matrix loop. Reducing the number of saved pairs from five to three cleared the stack traffic but still left 72 dependency waits. I withheld all four of those builds.

Here I use a short inline block for each pair. A vector load of two words feeds four multiply-adds in exactly the bank order of the later conversion. I restore the original five saved pairs. The update follows a zero-group wait and precedes the existing operand fences. The same 0x80 mask omits the late bias on the affected sixteen words. I kept all signed matrix operations and the same unsigned conversion. A carry past 32 bits is discarded at either placement. There is no saturating addition in this path.

I extracted the two load forms, decoded their register operands and ran the arithmetic and packing in a host test. Each version checked 4194304 accumulator words and packed bytes, including boundary values, both routed and other cases, all four thread positions, and distinct data for the remaining products. Seven deliberate errors were rejected per build. I checked the optimized and sanitized runs, host fixtures, cluster protocols and the active expansions in both toolkit versions.

Separate word loads and one two-word load gave identical instructions and resources for all 79 functions with each compiler. I chose the paired source. Relative to the control, CUDA 12.8 is unchanged and only the regular closing square changes on CUDA 13.4. The fourth-layer loop uses 1989 static instructions compared with 1956. It restores the 14 commits and 16 matrix dependency waits. The final conversion contains 23 shared pair loads instead of 27. The eight small matrix products begin 312 instruction slots after the last large matrix wait and end at 336. Both locations are six slots earlier. The kernel uses 168 registers with zero stack. These are compiled positions and I have no local H100 timing.

I retained the PR 2870 phase observation in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1815](https://github.com/Layr-Labs/tpow.fast/pull/1815) | dadon | 1309.793 | 1309.572 | 1405.68 | 367.32 | 0.2867 |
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
