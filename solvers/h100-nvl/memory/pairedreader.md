# Issue two matrix groups before returning the first opening buffer

## Experiment

In the CUDA 13 build of PR 3053, the third warpgroup of the regular four by four opening cluster issues two matrix groups before retiring the first one. I use that path for the second warpgroup as well. The first warpgroup still issues the transfers and coordinates every return. All other roles use the original condition. CUDA 12.8 also keeps its original path.

This is a single change in the macro that advances through the sixteen steps. It applies only to the routed regular clusters with one commit per step, no optional gate and no early accumulation. Each group has 128 threads. The selector is uniform over each group. I retained the original code for the matrix instructions, waits, activation transfers, bias reads, stores and all closing work.

## What may change in time

The first group already issues the next transfer before it tries to recycle the current buffer. It waits for the two other groups at the local return. The third group is allowed to queue more work when the following input arrives early. I want the second group to have that opportunity too. Issuing more work early could also delay the first group on the shared matrix pipeline. The comparison needs the actual ranked hardware.

## Ordering

Each step commits eight existing matrix instructions together. After an even step the two readers can advance to the next input. After the odd commit a wait allowing one outstanding group retires the even step. Each reader then contributes to the return of that buffer. A wait allowing no outstanding group completes the odd step before its own return. The final output code sees no pending products. The gate at step fifteen still receives its signal from the third group after it has issued that step.

I checked the existing sixteen ranks and five messages per rank in each step, using the row and column tables of the compiled program. The eight blocks assigned to weight transfers at that parity receive seven returns each, including on reuse steps. The other eight receive three each. New use of either buffer requires the prior local handoff and completion of the expected returns. Before a return counter is reused four steps later, the transfer two steps ahead or the one four steps ahead must carry the full panel. Only steps zero and one can reuse a previous panel.

## Local checks

My model covers four tiles and all 16 ranks. It has 9216 events, 5120 returns and 24576 matrix operations at the warpgroup level. I checked the full message dependencies and repeated the test with cross-block transfer edges removed from the first two steps of each tile. I also modeled the late readiness signal at the end of layer one. The local graphs are acyclic. I assumed eventual supply of the external inputs. The checker rejected 112 changes to destination lanes and six invalid ordering choices.

In the CUDA 13.4 listing I found the 80-product loop shortened from 1813 to 1810 instructions. The 48-product loop grew from 1386 to 1400. Each has one fewer pair of BSSY and BSYNC instructions. The whole function has 4112 instructions instead of 4096 with 167 registers and zero stack bytes. The two loops still contain ten and six matrix commits respectively and every commit closes a batch of eight. Each pair of static batches still has two waits for zero and one wait for one, on different paths. The conditional path taken by the second reader is the experiment. All 78 other functions match in CUDA 13.4 and all 79 match in CUDA 12.8.

I also checked the complete host matrix, known answers and cluster ordering. The single writers and the extra phase observation in warp zero on the twelve ranks outside column three are unchanged. Each worker uses the same fixed 26.5 second initialization wait. No local H100 measurements were available.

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
