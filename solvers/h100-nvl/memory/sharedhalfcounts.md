# Count two input publications and 32 reader returns in one word per half

## Reader and writer protocol

I started from my PR 3192, which was pending at preparation. That version uses two single-writer sweep numbers per pair and a vector load to test both values. I am testing a single 32-bit load and a threshold comparison. Each pair still has its own 128-byte row in the same reservation. I keep two counters, one for each half. Word two is a separate flag for the initial transfer from physical column zero.

I assign two publications and 32 reader returns to the same counter. To write a given half of visit i, counting from zero, both writers must observe a value of at least 34 times i. Each writer increments the counter by one using a release reduction on completing its half. The readers wait for 34 times i plus two with a scalar acquire, order the input transfers with a proxy fence and return a unit each at the original steps six and fourteen. The last total is 350064 per half per pair.

## Why these thresholds work

After both writers have posted, no writer can contribute again until all 32 readers have returned that half. Each reader needs both new publications before it can return again. From the start of a visit through its second publication, only the two writers can add to this counter. The next 32 increments are all reader returns. A fast writer can have posted already when its partner tests the initial value. The comparison accepts a value above the threshold, so that partner can still proceed. A return remains behind the transfer and the ordered flags on the other half stay independent.

I also made a local control with the same scalar read and separate counters for the returns. That control waits for two publications per visit in the first two words and 32 returns per visit in words eight and nine. The early input flag and all addresses outside the handoff are unchanged across these two builds.

## Checks

I explored 569 reachable states and 1068 transitions for a single half at each of four turn values for each protocol. I classified readers by how many have acquired and how many have returned. I rejected 11 injected errors including a missed writer, a missed reader, and replacing the writer threshold with an equality test.

I extracted the expressions for both layouts. Per layout I checked 432446 poll values across all 10296 lengths. I also ran 44 schedules with 245820 publications, 15729664 checks of stored column groups and 3932416 reader returns, checking the odd and even visits against the original transfer function. I rejected six mutations per layout and reran both CPU models with the address and undefined behavior sanitizers. The known vectors, common matrix, activation, prefetch and cluster tests passed.

Only two of 79 functions changed against my independent projection control derived from PR 3053. On CUDA 13.4 the opening uses 4120 instructions and 166 registers. The embedding uses 8776 instructions and 168 registers. Both have zero stack. On CUDA 12.8 the counts are 4512 and 9344. The reader retains the earlier 32-byte stack and the producer uses none. I checked the three scalar poll sites, their unsigned threshold branches and proxy fences, and both publication instructions.

The elected lane of warp zero still makes the additional PR 2870 phase observation on the twelve ranks outside column three before issuing step three. I kept the original fixed wait of 26.5 seconds before CUDA initialization in every worker. I have no local H100 timing.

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
| [3040](https://github.com/Layr-Labs/tpow.fast/pull/3040) | ymym-tymblack | 1325.573 | 1324.890 | 1427.64 | 362.18 | 0.2922 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3190](https://github.com/Layr-Labs/tpow.fast/pull/3190) | 0x471 | 1088.188 | 1088.034 | 1630.88 | 347.39 | 0.5184 |
| [3191](https://github.com/Layr-Labs/tpow.fast/pull/3191) | jrusakie | 1325.053 | 1324.199 | 1422.97 | 362.79 | 0.2647 |
| [3192](https://github.com/Layr-Labs/tpow.fast/pull/3192) | 0x471 | Pending at preparation | — | — | — | — |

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
