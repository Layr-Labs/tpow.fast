# Observe the final return after step one in the fourth layer

My PR 2870 added a phase observation to the double-buffered fourth layer. At a retained step one the regular load helper is skipped. Column three observes the old step fifteen return inside the split input helper. The other twelve ranks need an observation before receiving the step three returns. My control observes in the first warp at step zero.

I moved that observation past the expansion for step one in the routed closing path. The elected lane of warp zero on those twelve ranks now waits immediately before entering the loop that starts at step two. This gives another matrix batch time to finish while a previous return is still outstanding. It could also defer the step three request on the critical path. The active count, expected parity, address and observer remain the same. The initial visit still skips this extra wait.

The first warp supplies the step three transfer from the same block. A step three receipt to a block requires an activation or weight multicast from it. The new observation precedes the issue by that warp. For column three the earlier wait in group one precedes the step one join with group zero. The test checks the masks, return ranks, the issue site and the order in the preprocessed device code. Eight blocks receive three votes and eight receive seven. My dependency model covered all 80 paths. It rejected 288 individual edge removals, a cycle and three broken phase sequences. I replayed 164,720 observations of the old final phase across 10,296 visits. There are 10,295 continuing transitions. Multiplying by sixteen successful observations per transition gives the replay count. I included the four existing column three observers. Only the twelve outside column three move. The separate offline version checks all sixteen ranks in warp zero and retains the column three check.

Only the routed 4 by 4 closing kernel changes among 79 functions on each compiler against my independent projection control based on PR 3053. CUDA 13.4 uses 4672 instructions, 168 registers and zero stack. CUDA 12.8 uses 5016 instructions with the prior eight-byte stack and four local accesses. Both have 128 static phase checks and 152 integer matrix instructions. In each listing two phase checks at offset 0x1c028 followed the first 88 matrix instructions in the control. One now follows 88 and the other 96. This is a static location check. It cannot measure elapsed wait time.

I kept the normal first and third layer counts, projection requests and host allocation order. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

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
| [3195](https://github.com/Layr-Labs/tpow.fast/pull/3195) | 0x471 | 1323.346 | 1322.671 | 1426.42 | 363.05 | 0.3332 |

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
