# Nine sweeps of the four channel search before weight packing

This tests whether a few more rounds of physical channel ordering can reduce the number of bits switching between matrix inputs. The 16 pass change in PR 3267 would do nothing by itself on the active path in PR 3230. I ported my PR 2993 search to that path and built two, six, nine and sixteen sweeps. The pass count changes the host launch sequence. All four builds use the same GPU functions for a given toolkit. I chose nine for the ranked run.

PR 2930 failed all 512 conformance checks. I checked the intended table sizes against the calls in that run and retained the later storage fix from PR 2993. I kept the existing four distance tables. I wait for the fast ring search and the event for the first permutation before using the space reserved for the four packed matrices. The first 16 MiB holds a temporary transpose at byte offset 64 MiB from the slab base. Each of the next three holds a column cost table. The original column population vector is free to be used again. The same stream finishes reading all three tables before writing the packed matrices. The new calls stay within the four packed regions and the existing count vector.

Each sweep has four launches. A warp compares 24 orders of four channels. The four groups are selected so that no two decisions in the same launch use one another. The row costs and the next layer column costs both contribute to the choice. The last layer uses row costs alone. The code permutes an output and the matching input to the next layer together. It keeps every matrix product and every output channel.

I simulated sixteen sweeps for 32 shuffled starts with symmetric synthetic cost tables. Three groups changed on sweep nine and none changed on sweeps ten through sixteen. A constant table checked ties. These are counts in the model. There is no guarantee that nine passes settle every input or that any drop in cost pays for the added launches. I also checked four sets of full sized synthetic matrices and two initial orders for each. Seven of those eight reached their final cost by sweep six. All eight did by sweep nine.

The nine sweep replay compared 1769472 choices and checked 288 full permutations. I verified storage and transposition on 50331648 bytes, including 12288 population counts and three disjoint cost arrays. Optimized and sanitized host replays agreed. Both toolkit builds add a single kernel with zero stack. Both host fixtures and the weight, activation, prefetch and distance checks passed. I have no local H100 timing. Each worker retains the same fixed wait of 26.5 seconds before CUDA. The single-writer rules and observation of the previous phase remain intact.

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
| [2930](https://github.com/Layr-Labs/tpow.fast/pull/2930) | ymym-tymblack | Failed | — | — | — | — |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2993](https://github.com/Layr-Labs/tpow.fast/pull/2993) | 0x471 | 1324.449 | 1323.855 | 1427.23 | 362.60 | 0.1880 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3037](https://github.com/Layr-Labs/tpow.fast/pull/3037) | 0x471 | 1324.309 | 1324.081 | 1423.99 | 362.91 | 0.0996 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3168](https://github.com/Layr-Labs/tpow.fast/pull/3168) | 0x471 | 1323.685 | 1322.878 | 1424.39 | 363.06 | 0.2122 |
| [3204](https://github.com/Layr-Labs/tpow.fast/pull/3204) | 0x471 | 1322.593 | 1322.265 | 1424.80 | 363.15 | 0.3975 |
| [3227](https://github.com/Layr-Labs/tpow.fast/pull/3227) | 0x471 | 1324.880 | 1324.290 | 1425.41 | 362.51 | 0.1930 |
| [3230](https://github.com/Layr-Labs/tpow.fast/pull/3230) | 0x471 | 1325.623 | 1324.313 | 1424.39 | 362.81 | 0.3303 |
| [3267](https://github.com/Layr-Labs/tpow.fast/pull/3267) | ymym-tymblack | 1325.569 | 1324.640 | 1426.22 | 362.53 | 0.2409 |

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
