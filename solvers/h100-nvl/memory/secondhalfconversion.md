# Start the second half of fourth layer conversion after step thirteen

This is a larger version of my paired load experiment in PR 3213. I extended the update from the last four pairs to the last sixteen. The closing square spends more instructions after step thirteen to shorten the conversion after step fifteen. I want to test the trade on an H100 under the ranked load.

In the regular fourth layer the first five pairs are held in registers. I leave those alone. Of the other twenty seven pairs I handle the final sixteen at the existing zero-group wait after step thirteen. Each shared load supplies two columns of two rows. I add the matching unsigned bias times the inverse of the odd multiplier directly to each accumulator. Two more steps can still contribute to these sums. When the original conversion multiplies each sum, the added term becomes the original bias modulo the word size. I use the matching mask 0xf0 to omit the same bias in conversion groups four through seven. The matrix additions remain signed and nonsaturating. I did not move any waits, operand fences, row writes or projection instructions in the source.

I built eight and sixteen pair variants with CUDA 13.4 and 12.8. The only device function that changed against my independent projection control was the regular closing square with 13.4. The fourth layer grew from 1956 to 2005 and 2037 instructions respectively. The projection begins 318 instruction slots after the last large matrix wait in the control. My earlier four pairs shortened that to 312. The new builds shorten it to 308 and 300. The sixteen pair build leaves eleven pair loads after the wait and puts the final small matrix instruction at slot 324 instead of 342. It uses 168 registers, zero stack, 14 matrix commits, 16 matrix dependency waits and 13 arrivals in that loop. These counts do not measure elapsed time. The earlier additions might stall the next two groups enough to lose more cycles than the projection saves. I will compare the official five-trial median and the last three trials with my four-pair result.

I checked the register operands of the extracted update, then compared the arithmetic and packed bytes against the original expression for 4194304 words in each build. Both the optimized and sanitized versions passed with boundary values, random sums, the contributions from the remaining steps and all four lane positions. Seven injected errors per build failed. I also ran host fixtures, transfer checks and instruction checks, including 87 altered listings for this version.

I retained the PR 2870 phase observation in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1815](https://github.com/Layr-Labs/tpow.fast/pull/1815) | dadon | 1309.793 | 1309.572 | 1405.68 | 367.32 | 0.2867 |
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
