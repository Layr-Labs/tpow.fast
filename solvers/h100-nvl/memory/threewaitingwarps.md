# Use one barrier instruction for all three opening warps

## Experiment

I started from all fourteen implementation files of PR 3053. Its regular opening kernel gives three warps a local barrier at each handoff. The first warp waits and can send five return messages. The other two report their completion and move on without waiting. Those paths require a branch within the return sequence.

I let all three warps execute one common synchronization. I left the five sending lanes in the first warp of the first group. The result uses one fewer static branch per compiled wait site without changing the amount of return traffic. The extra time spent waiting by the other groups could offset that reduction. Only a ranked measurement can tell.

## Scope of the change

The new template choice is active on CUDA 13 for the routed four by four opening tiles. The default argument selects the original path for the closing kernel and all smaller tiles. The CUDA 12 build also keeps its original path. I compared a second local build where the third group has the five sending lanes. The first group gave the shorter code and is still responsible for issuing transfers.

I kept the existing number of matrix operations, the order of the commits and the number of completed batches required for each buffer. The second group drains one step at a time. The third may queue the next odd step before retiring the even step. In PR 3143, making both groups retire pairs lost over ten TOPS in the median. Here the three groups meet only after the waits in PR 3053.

## Participation and progress

Only the first warp of each 128-thread group joins. The check for a local thread index below 32 is warp uniform. All three of these warps execute the same barrier with a count of 96. The gate number remains six for physical buffer zero and seven for buffer one. Slot zero uses lanes zero through four and slot one lanes two through six. The original destination table and return addresses are unchanged. Each rank sends five messages. The eight ranks supplying weights for that step receive seven returns apiece. The other eight each receive three.

The first group issues the next transfer before the current group handoff. This allows group two, counting from zero, to reach the next odd commit before reporting completion of the even buffer. At the final pair, group two reports the step fifteen stagger before it reaches the return of step fourteen. Group one can therefore wait at the step fourteen barrier and then enter the final stagger without creating a circular wait. The end of the visit still drains the last batch before use of its outputs.

## Verification

I modeled sixteen ranks, four visits, 9216 local events and 5120 messages, including the late signal in layer one. I tested full input and removed cross-block dependencies for the first two reusable transfers. I checked for cycles and premature reuse in the graph with all three waiting groups. The model assumes eventual delivery of external inputs. The checker rejected 118 routing and ordering faults and 90 sender faults for each expansion.

The large opening function in CUDA 13.4 shrank from 4096 to 4032 instructions at 167 registers and zero stack. The second layer loop shortened from 1813 to 1768 and the first layer loop from 1386 to 1362. Branch counts fell from 142 to 127 and from 110 to 101. I checked every eighth product for the matrix commit, all 24 corresponding local wait sites and 48 separate alterations of the wait levels and participation counts. The other 78 functions match, and all 79 match in CUDA 12.8.

The host checks covered the known vectors, full matrix layout, single writers and cluster protocol. The extra phase observation in warp zero of PR 2870 stays in place. All workers keep the same fixed 26.5 second initialization wait. No local H100 timing is available.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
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
| [3143](https://github.com/Layr-Labs/tpow.fast/pull/3143) | 0x471 | 1313.146 | 1312.705 | 1427.84 | 364.88 | 0.2107 |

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
