# Retire one group per step across the regular opening cluster

## Experiment

Starting from all fourteen files of PR 3053 I changed the retirement choice in the regular opening macro. I compiled the single-step path already used by groups zero and one for the third group too. On every step a group commits eight signed matrix products, waits for them all and reports completion for that buffer.

The change applies only to the large routed opening tiles when the compiler is CUDA 13, the batch has eight products, the optional gates are off and there is no early accumulator use. All other paths retain their original selection. Neither the matrix instructions nor the layout of their operands changed in the source.

## Why test it

The original third group advances from an even step to the odd step without draining the even batch. This lets that warpgroup use the other buffer earlier. It also requires a different return sequence from the one used by the issuing group. Giving the second group the same treatment in PR 3143 lost 10.320 TOPS on the median. Extending the third group alone across pair boundaries in PR 3145 lost 0.772, with a warmer start in each trial.

The present change gives up early issue of the second batch to simplify control flow. It eliminates the branch that chose between single and paired retirements for the regular cluster. The next transfer can still overlap the current products because group zero issues that transfer before encountering the current local return. The main risk to performance is that the matrix unit has less work queued.

## Safety and ordering

The three groups continue to use local gates six and seven for physical slots zero and one. Their first warps each participate, giving 96 threads. The earliest time a buffer can be returned by any reader now follows a wait for zero pending groups on that step. The issuing group still waits for the other two groups before it sends five messages on the original lanes. The eight ranks supplying weights receive seven returns each and the other eight receive three each. Buffer reuse and the four alternating return addresses follow the original schedule.

The final signal still goes from group two after its last commit to group one before its own last commit. Group two can report completion of step fourteen without waiting on group one. The final input transfer is already issued by group zero before the return of step fourteen. I checked the local dependency graph with this stagger and the additional late signal for layer one.

I simulated four visits over sixteen ranks. I checked both the full transfer graph and the graph without cross-block dependencies for the first two reusable transfers. Each has 9216 local events and 5120 messages. I checked the physical slots, the commit order, the return counts and the path from observation to counter reuse. The verifier rejected 112 changed lane destinations and twelve order faults across two paired reference configurations. External inputs are assumed to arrive eventually.

## Generated code

The regular opening function in CUDA 13.4 shrank from 4096 to 3952 instructions and from 167 to 166 registers with zero stack. The second layer loop shortened from 1813 to 1724 instructions and the first from 1386 to 1332. Branch counts fell by 20 and 12 respectively. The two loops have 16 compiled wait sites in total, down from 24. Both schedules execute sixteen waits per reader per visit. I checked all 16 remaining sites and rejected 48 changes to wait levels or participation counts.

I also built the alternative that pairs the second group alone. That needed 4088 instructions and 167 registers. In both builds the other 78 functions match PR 3053 in CUDA 13.4, and all 79 match in CUDA 12.8. The local host checks covered known vectors, full matrix layout, single writers and cluster ordering. Warp zero still performs the phase observation from PR 2870. Every worker retains the fixed 26.5 second initialization wait. No local H100 timing is available.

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
| [3145](https://github.com/Layr-Labs/tpow.fast/pull/3145) | 0x471 | 1322.694 | 1322.432 | 1426.42 | 362.79 | 0.2122 |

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
