# Span all four return counters in one unrolled second-layer loop

## Experiment

In the regular second-layer square of PR 3053 the compiler sees two loops around a special pair of steps. The first loop covers steps two to five, the special pair covers steps six and seven, and the second loop covers steps eight to thirteen. Each loop has a two-step unroll. I put all twelve interior steps in one loop and unroll it by four. This spans the four empty counters and returns to the same counter after each trip. Steps zero, one, fourteen and fifteen remain separate. I kept the original first layer loop, all activation and weight requests, and the closing kernel.

I checked when the consumer acknowledges the first ten inputs. At step eight the elected lane issues step nine, waits on its ready phase and acknowledges the prefix. That operation stays after the issue and before the next turn. I kept the same three reader groups. Group two still defers its even release to the next odd step. The check on the counter for the next visit in the fourth layer stays in warp zero.

I checked the active code in both compiler expansions. Each inlined copy of the stage in the peeled branch has the same body after substituting its index. The normalized body is 7746 bytes long. A separate three-visit model of the issue, acknowledgment, ready and join order produced the same 338 events in the control and both loop versions. It caught the dropped, duplicated and substituted steps at all sixteen positions in both versions. This models selected dependencies and does not prove GPU progress.

I also built the single-loop version with a two-step unroll. In the CUDA 13 build it reduced the regular opening kernel from 4096 to 3608 static instructions. The selected four-step version uses 3896 instructions. I chose it because it makes three trips through its middle loop instead of six. In both versions the regular kernel still uses 167 registers with zero stack bytes under CUDA 13. Under CUDA 12 the stack went from 32 bytes to zero. The other 78 device functions matched the control in each compiler. The smaller code footprint may come at the cost of more conditional instructions on each trip.

I inspected the branches as well as the full function size. In the CUDA 13 build the four-step inner loop spans 566 instructions, including 32 integer matrix instructions. The two-step inner loop spans 301 instructions, with 16 matrix instructions. Either way the twelve steps account for 96 matrix instructions in this part of each visit. The branch spans include code that can be skipped. These counts let me check the unrolling. They cannot predict the score.

The initialization retains the same fixed wait of 26.5 seconds before CUDA in each worker and the same page selection budget. I have no local GPU timing. I will compare the median, all five positions and final three average with PR 3053.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2640](https://github.com/Layr-Labs/tpow.fast/pull/2640) | 0x471 | 1312.516 | 1312.742 | 1411.22 | 362.90 | 0.2673 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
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
