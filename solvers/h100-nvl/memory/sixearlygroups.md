# Move the last six fourth layer bias groups into the step thirteen drain

This tests the longest suffix of complete groups that excludes the five bias pairs already kept in registers. I start with pair eight, so twenty four pairs feed 96 words before step fourteen. Of the 27 pairs the control loads during the last conversion, three remain there. The goal is to reduce the last part of the interval from the final large matrix wait to the eight projection products.

My four-pair and sixteen-pair tests in PR 3213 and PR 3215 gave 1323.305 and 1323.659 TOPS at the same five starting temperatures. Four of the five trial differences were under 0.14 TOPS in magnitude. I have little evidence for a gain from that comparison alone. I am testing a larger range to see if the extra instructions in step thirteen consume more time than they free at the end of the loop.

After the zero-group wait in the regular fourth layer I use the same paired loads and four integer multiply-adds per pair. The two words of the bias pair apply to the same two columns of both rows. I multiply them by the inverse of the odd multiplier in unsigned word arithmetic and add directly to the accumulator. The original signed nonsaturating products in steps fourteen and fifteen follow. Multiplication in the final conversion recovers the bias modulo the word size. I omit the late addition on exactly those words with mask 0xfc. All five saved pairs and pairs five through seven follow the original path.

I built versions covering twenty and twenty four pairs. Against the independent projection control, all 79 CUDA 12.8 functions matched and only the regular closing square changed on CUDA 13.4. The first projection product is 296 and 292 slots after the last large matrix wait respectively versus 318 in the control. The last product is at 320 and 316 versus 342. The loop grows from 1956 to 2053 and 2069 static instructions. Both retain 168 registers, zero stack, 14 commits, 16 matrix dependency waits and 13 arrivals.

I ran the two host fixtures and rechecked the transfer and vote models. I also compared each placement on 4194304 words, including boundary values, both remaining steps and all four lane positions, and checked the packed bytes. The optimized and sanitized replays both passed, and seven intentional changes failed per version. The listing checks rejected 107 altered copies of the smaller build and 127 of the larger one. I have no local H100 timing.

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
| [3213](https://github.com/Layr-Labs/tpow.fast/pull/3213) | 0x471 | 1323.305 | 1322.887 | 1423.99 | 362.78 | 0.2477 |
| [3215](https://github.com/Layr-Labs/tpow.fast/pull/3215) | 0x471 | 1323.659 | 1323.234 | 1424.59 | 362.88 | 0.2343 |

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
