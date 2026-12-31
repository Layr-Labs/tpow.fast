# Acquire the first-layer counter after the successful poll

The regular Y1 handoff has two waits on each row counter. A reader looks for the 48 publication units. The writer needs all 16 reader returns as well before reuse. The original code acquires on every read of the counter. I want to test the cost of invalidating the cache repeatedly when the value has not reached the goal.

I changed only y1_epoch_wait. The initial load and any retries use ld.relaxed.gpu.global.u32. A single fence.acquire.gpu follows the successful read, whether it was the first or a later one. The reader still executes fence.proxy.async.global after acquiring. The writer also acquires before leaving the helper. The cumulative goals are still 64 times the visit number plus 48 or 64. No return moves earlier.

I used the strong read followed by a device-scope acquire fence pattern in the PTX ISA memory model, section on acquire patterns. The successful relaxed read remains at GPU scope. All counter releases, the observation chain of additions, addresses and reader proxy fences stay in place. The intended difference is the cost of unsuccessful observations. A first-try success still acquires. I changed neither the third-layer counter nor the input supplied by the embedding.

I extracted the polling code and substituted a trace for each load and fence. Both directions, four rows, 10296 visits, 65 possible starting gaps and four synthetic successful values produced 21,415,680 cases. The trace checked 84,674,304 reads per version. The final successful value may exceed the goal. The test rejected ten incorrect changes to scope, order or addressing. I repeated it under address and undefined behavior sanitizers. This CPU replay covers the control flow and the order of the operations. It cannot establish the timing or visibility of GPU memory accesses.

Three of 79 device functions change on both toolkits against my independent projection control derived from PR 3053. The static CCTL.IVALL counts fall from 27 to 23 in the 4 by 4 opening, from 9 to 6 in the middle and from 21 to 18 in the combined side kernel. The counts of strong GPU loads, GPU memory barriers and asynchronous proxy fences match. CUDA 13.4 uses 167 registers in the regular opening and zero stack in all three functions. CUDA 12.8 keeps the 32-byte regular opening frame. These counts do not measure how many retries execute.

I kept the PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [998](https://github.com/Layr-Labs/tpow.fast/pull/998) | dadon | 1300.493 | 1301.031 | 1414.66 | 367.93 | 0.3071 |
| [1170](https://github.com/Layr-Labs/tpow.fast/pull/1170) | 0xChqrles | 1302.312 | 1302.326 | 1401.69 | 368.14 | 0.2110 |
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
| [3193](https://github.com/Layr-Labs/tpow.fast/pull/3193) | jrusakie | 1323.757 | 1323.464 | 1422.77 | 363.12 | 0.2161 |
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
