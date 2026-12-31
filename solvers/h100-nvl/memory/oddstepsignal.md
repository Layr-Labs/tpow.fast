# Signal even input returns between two halves of the odd step

This keeps the input requests of my PR 3230 at their original positions. In my PR 3284 I put seven of them after the preceding matrix commits. It lost 47.826 TOPS on the median with five matched starting temperatures. I now change when the last group can free the previous input.

On CUDA 13 in both regular opening layers I split the matrix batches of steps one, three, five, seven, nine, eleven and thirteen into two halves. Group two retains the even input while it starts the first four operations on the odd input. It then waits for all but the newest batch. This retires all of its operations reading the even input. Its first warp signals the local gate for that slot. It can start the second half of the odd step after this return. The wait before returning the odd input still drains all remaining operations. My PRs 3033 and 3238 tested a related early return for one input in the closing kernel. Here that kernel stays unchanged.

I kept the same batch structure for all three groups. With a split for just the issuer in a related local experiment the compiler serialized the regular kernel. Here I use an explicit operand fence and group arrival before the second half. The regular opening listing has 128 matrix operations, 22 arrivals and 24 group waits. In the two loops I counted six sites with a wait between two groups of four matrix operations. The transfers still precede the first four operations. The full listing keeps 4096 instructions, 167 registers and zero stack. All other 78 functions match PR 3230 in CUDA 13 and all 79 match in CUDA 12.8.

Optimized and sanitized host tests checked 3706560 requests after step zero, 11860992 slot releases and 864864 split steps across both routing modes, three roles, two compiler gates and two initial joins. The tests found 288288 returns between the panels. The model checks the number of pending commits and the ownership of the slots. An independent graph checks the order across sixteen blocks in a visit. Both host fixtures and the weight, activation, prefetch and distance checks passed. Each worker uses the same fixed wait of 26.5 seconds before CUDA. The single writers and prior phase observation remain intact.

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
| [3033](https://github.com/Layr-Labs/tpow.fast/pull/3033) | 0x471 | 1324.446 | 1323.741 | 1424.59 | 365.49 | 0.2712 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3238](https://github.com/Layr-Labs/tpow.fast/pull/3238) | 0x471 | 1324.745 | 1323.640 | 1422.97 | 362.60 | 0.3005 |
| [3284](https://github.com/Layr-Labs/tpow.fast/pull/3284) | 0x471 | 1277.797 | 1277.167 | 1467.91 | 354.41 | 0.2855 |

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
