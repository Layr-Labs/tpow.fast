# Use the third group to signal both halves of the final multiply

## Experiment

In the 4 by 4 fourth layer, group two reaches step fifteen before group zero can start its step fourteen multiplies. Group zero issues both transfers. It sends the high panel at thirteen and the low one at fourteen, before it waits on named barrier nine. I kept those sends exactly where they are. My change uses the waits that group two already performs to avoid repeated waits in the other two groups.

## Why these consumers have both panels

* The two counters cover disjoint 57344 byte panels. The regular route for each has two 12288 byte activation slices and two 16384 byte weight halves. Every thread in group two waits for the high counter at the visit parity, uses the high panel, then waits for the low counter at parity one before using the low panel. The fast and ordinary counters each retain 128 direct observers.
* All 128 threads in group two arrive at barrier nine after those two observations. Group zero synchronizes all 128 of its threads on that same 256-thread barrier before doing its step fourteen arithmetic. Its arrival on barrier four follows the synchronization on nine. Group one synchronizes on four before reading either panel. This ordering also covers the different panel order in group one. The later barrier ten is unchanged.
* The elected lane in group zero still follows the input and buffer rules for the next visit. The two waits on step fifteen at the end of step fourteen are redundant for that lane because its own barrier nine synchronization has already completed. I removed those waits on this route only. Each phase is observed before the next use. The group zero and group one handoffs are downstream of both successful waits. The step-one return checks in PR 2870 are untouched.

This relies on the [PTX synchronization rules](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#memory-synchronization) for named barriers and the [completion fence for asynchronous bulk copies](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-bulk-tensor-copy-completion). There is no new polling or conditional early exit. The other shapes keep their waits.

## Checks

I checked all eleven expansions and compared the two compiler inputs to my local control. The event check starts with the two per-thread waits, accounts for each arrival and synchronization separately, and requires the appropriate completion to precede every panel use. The test exercised 24576 uses across all 32 issuer positions. It rejected four ordering errors and two cycles. A separate check verifies both activation slices and both weight halves for each logical row and column.

On both CUDA 13.4 and 12.8 the other 78 device functions compiled identically to that control. The CUDA 13.4 square kernel stays at 4664 static instructions with 168 registers and zero stack bytes. Its fourth-layer loop drops from 1956 to 1954 instructions. Within it I counted 69 phase checks instead of 78, 178 branches instead of 188, 29 reconvergence pairs instead of 31, the same 72 integer matrix multiplies and 16 waits for those multiplies. CUDA 12.8 keeps an eight-byte frame and reduces the loop from 2110 to 2102 instructions. These are counts in compiled code and a host model of the dependencies. I have no local GPU speed measurement.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |
| [3033](https://github.com/Layr-Labs/tpow.fast/pull/3033) | 0x471 | 1324.446 | 1323.741 | 1424.59 | 365.49 | 0.2712 |
| [3035](https://github.com/Layr-Labs/tpow.fast/pull/3035) | 0x471 | 1323.471 | 1323.029 | 1426.42 | 362.85 | 0.2566 |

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
