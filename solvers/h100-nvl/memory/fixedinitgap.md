# Reserve the last 1250 ms of the fixed cooldown until setup finishes

## Experiment

The direct control is PR 3053. Every worker in that solver waits 26500 ms before its first CUDA call. Each worker here waits 25250 ms there, performs the same setup, then waits a fixed 1250 ms before returning success from tpow_init. Both waits use compile time constants. There is no input, trial, sensor or timing dependent choice of delay. The setup timeout still starts after the first wait. The code from the start of tpow_run to the end of the file stays byte identical.

I want to know whether the activity of setup affects the start of useful work. Allocation, page sampling and the startup checks intervene between the original wait and READY. I moved part of the interval to the far side of that work. A lower starting clock after an idle interval could offset any benefit. The gate temperature alone cannot answer this question.

The fixed wait in tpow_init follows the ranked contract in docs/HARNESS.md, including the 30 second limit. I kept the total at 26.5 seconds. The 94 scored archives I inspected between PRs 2955 and 3053 include 658 initialization times with a median of 27.259 seconds and a maximum of 28.642. This provides a check on past variability. It does not guarantee a particular initialization time for the new build.

I checked both parts of the fixed interval in the source and both compiler inputs. A second build holds back 2500 ms instead and uses 24000 ms at the start. In each build, replacing the two fixed calls by the original one restores the same setup logic. Eight negative checks include changing a duration, moving the timer, changing the sign of the subtraction and injecting an input dependence. I compared the instruction encodings and resources of all 79 device functions under CUDA 12.8 and 13 against PR 3053. I checked the two calls and constants in the compiled host function separately.

I will compare the five-trial median, all five positions and the last three trials against PR 3053 and the repeated control represented by PR 2957. A single faster first trial is insufficient evidence.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1301](https://github.com/Layr-Labs/tpow.fast/pull/1301) | 0xChqrles | 1305.656 | 1305.831 | 1410.81 | 366.09 | 0.2993 |
| [2211](https://github.com/Layr-Labs/tpow.fast/pull/2211) | 0x471 | 1311.477 | 1310.016 | 1410.41 | 365.67 | 0.5329 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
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
