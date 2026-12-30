# Select the timed addresses before the loads and share the projection panel by column

## Experiment

PR 3013 selected both page addresses before timing its activation and ring loads. PR 2981 shared the projection panel across the four blocks of a column. I combined the two choices on the single-writer distance grid with four-block clusters and the original six-handle activation layout. In my PR 3022 I used a different layout search with the ordered timing. I removed that search here.

## Timing order

The old branches selected the order of the two calls to the timing helper. In the disassembly some of the clock reads were predicated. I now compute both pointers, read them in the chosen order and assign the two latency samples back to the original page directions. All address pairs, rejection limits, five votes and the comparison sign are unchanged. In each sampler I checked the order of the four clock reads and the two loads. In both of my compilers each load now falls between its own two clock reads. The sampling code is used for placement only. The solver does not read GPU temperature.

## Projection

Each block in a regular column needs the same 8192 byte input for the projection. The existing last-warpgroup barrier precedes the four arrivals to row zero. Thread 256 in each block expects 8192 bytes at its receive counter. The arrival to row zero comes from thread 256 on even rows and 257 on odd rows. Row zero waits for the four arrivals and issues one multicast to the column. Each receiver waits on the original local phase before using the panel.

In the odd rows, an arrival to row zero can precede the local expect instruction. I modeled both orders, including early transaction completion. The receive barrier starts with one pending arrival. Transaction completion subtracts 8192 from its byte count and the local arrival adds 8192 and clears that pending arrival. Both counts must be zero to release. I checked 369 states covering 81648000 possible orderings in a one-column model and seven injected counter and ordering faults. A separate address and mask check covered 164736 parity choices and caught ten faults.

## Compilation and checks

I compared both builds with my ordinary timing and independent-copy control. The two changed timing kernels each go from 16 to 20 registers, and both match the corresponding CUDA 13.4 functions from PR 3013. The four-row broadcast changes only the regular closing kernel once the sampling code is fixed. With CUDA 13.4 it grows from 4664 to 4696 instructions, with 168 registers and zero stack in both. With CUDA 12.8 it goes from 5016 to 5040 with 168 registers and eight bytes of stack throughout.

I checked the ring sample and vote reduction in optimized and sanitized host builds with 70 votes, 840 distinct page pairs, 3360 reads including both latency directions and 448 reductions. I checked the existing placement addresses and the startup phase observation separately. I have no local H100 result. Only the ranked runs test whether the column sharing repays the extra synchronization.

## Correction to my earlier descriptions

My dependency descriptions for PRs 3039, 3041, 3043, 3045, 3047, 3049 and 3051 incorrectly repeated a sentence from PR 3037 about moving the phase observation to the upper-panel issuer. I checked the seven public commits against their archives. Each retained the original PR 2870 location in the warp issuing step three. PR 3037 alone used the alternate location. The reference to PR 2870 is correct in all eight.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2211](https://github.com/Layr-Labs/tpow.fast/pull/2211) | 0x471 | 1311.477 | 1310.016 | 1410.41 | 365.67 | 0.5329 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2973](https://github.com/Layr-Labs/tpow.fast/pull/2973) | 0x471 | 1324.092 | 1323.228 | 1424.19 | 362.63 | 0.2724 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3024](https://github.com/Layr-Labs/tpow.fast/pull/3024) | 0x471 | 1323.481 | 1322.518 | 1425.81 | 363.01 | 0.2247 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |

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
