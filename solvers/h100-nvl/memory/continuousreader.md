# Keep one matrix group pending across pair boundaries in the opening kernel

## Experiment

I started from all fourteen files of PR 3053. Its third reader in the opening kernel queues steps zero and one together, waits for zero to finish, returns its buffer, then waits for one to finish before starting two. The same sequence repeats through the visit. I keep at most one group pending across those pair boundaries. The other two groups follow their original paths.

On CUDA 13 I change only the regular four by four opening cluster with the full eight-product commit, no early accumulator use and no optional gate. I left the closing kernel, the smaller clusters and the CUDA 12 path intact. My earlier paired-reader variant in PR 3143 was under validation at preparation. The present build changes which steps the third reader can overlap. It does not pair the second reader.

## Buffer lifetime

Each of the sixteen steps still commits eight signed matrix products. The shape and accumulator operands stay fixed. After the first commit the third group advances directly to the second input. At every later commit t the third group waits for at most one group to remain pending before reporting completion of t minus one. Its local barrier is six plus the low bit of t minus one. The next bit of the same previous index selects the return address. At the final step it must still wait for zero pending groups before returning the final buffer. It then uses the original output code.

For each step the issuing group can start the next transfer before the current local return finishes. This is what lets the third reader advance. Each request still waits for the previous use of its own buffer, two steps back. The producer waits for all three readers before sending the five return messages. The eight ranks supplying weights receive seven messages each and the other eight receive three each. I kept the stagger that lets group one enter the last matrix step after group two has committed it. Here the group indices start at zero.

## Evidence

I checked the same 16 ranks over four tiles, including the late readiness at the end of layer one. Each graph contains 9216 events, 5120 messages and 24576 matrix operations at the group level. I tested full transfers and also removed the cross-block transfer dependencies on steps zero and one, which can reuse previous data. A full input at least once in the next two uses of a physical slot orders observation before the next return to the same counter. These graphs have no cycles under eventual external supply. I rejected 112 incorrect lane destinations and 24 ordering faults across four configurations.

The large opening function in CUDA 13.4 has 3952 instructions compared with 4096 for PR 3053. It uses 168 registers instead of 167, with zero stack bytes. The 80-product loop shrank from 1813 to 1660 instructions, and the 48-product loop from 1386 to 1318. There are also more static branch and wait instructions. A short listing does not establish a speedup.

I checked the commit at every eighth matrix instruction and the two local barrier operations associated with every compiled wait. The two loops have 19 and 11 wait sites. Changing each wait limit and each of the two participant counts separately gave 90 rejected cases for this listing. All other 78 functions match on CUDA 13.4 and all 79 match on CUDA 12.8.

Host checks covered the known vectors, full matrix layout, single writers and cluster ordering. Warp zero still makes the additional phase observation from PR 2870. The fixed 26.5 second initialization wait is unchanged for every worker. There is no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2424](https://github.com/Layr-Labs/tpow.fast/pull/2424) | 0x471 | 1311.034 | 1310.492 | 1416.49 | 365.58 | 0.3917 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2878](https://github.com/Layr-Labs/tpow.fast/pull/2878) | 0x471 | 1322.395 | 1321.319 | 1421.15 | 363.54 | 0.3243 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3143](https://github.com/Layr-Labs/tpow.fast/pull/3143) | 0x471 | Pending at preparation | — | — | — | — |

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
