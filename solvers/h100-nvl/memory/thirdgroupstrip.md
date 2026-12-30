# Run additional first and second layer tiles on the embedding input group

## Experiment

My PR 3185 was pending at preparation. It compacts the online input ring to four slots while keeping the embedding weights resident. I started from those two source changes on the PR 3053 family with independent projection transfers. Here I use the free space for first and second layer work by the four input groups, one warpgroup per embedding block. The two existing consumer groups still compute all the embedding outputs.

I studied the additional 128 by 256 tiles in the series starting with sean-regents PR 2183, the separate three-slot path in the earlier 0x471 PR 2774 and the wider redistribution in PR 2900. I chose a 64 by 128 signed integer tile. A single warpgroup can own it throughout. All original input, deferred and closing work remains. I did not use a timing or temperature decision.

## Scheduling

For n strips assign floor(n / 128) complete strips to these four groups. With 10296 visits the ordinary main, middle and side roles compute the first 10216 strips of both layers. The four input groups compute the other 80 strips. This divides only the opening. The closing sees the same number of strips at the same addresses.

At the beginning of each complete period supply one strip from the tail. Number all ordinary strips consecutively for the reversing weights, input publications and returns. Preserve the physical input order for source slot phases and deferred work. Each group's 64 rows cover half an input tile. Each group handles three such halves per strip. It runs 32 first-layer and 32 second-layer tiles per half, two tiles during each of turns 2 through 97. The other turns leave room to finish before any extra storage is reused.

Both blocks of each pair store the additional embedding output in the existing opening ring. Each posts its own release signal in the unused suffix of the input return array. The reading group acquires both signals, joins its four warps and orders the bulk reads. The extra first-layer output is private to the producing warpgroup. It uses a proxy fence and a group meeting before the second layer. The paired first and second layer weights stay in their ordinary locations. The final output goes directly to the standard six-handle activation layout.

## Checks

I checked all 10296 possible positive lengths and replayed the detailed schedules for 652 lengths including every whole grid count and the period boundaries. I replayed three 12 KiB transfer stages across two extra strips including all barrier parities and the drain. A dependency graph for one pair and the regular reader returns passed 16 schedules. The stage and graph checks caught 20 injected errors. I checked the receive, release and wrap order across the two input blocks.

For a separate CPU arithmetic test I compared the two layers of all 768 rows and 4096 columns with an unpacked dense reference on synthetic signed inputs. I checked all 6291456 result bytes, 49152 stages and 3953664 activation base addresses. I checked the full weight placement and included extreme signed values. Address and undefined behavior sanitizers passed on two 64-row slices and the input assignment replay. These are models, with no local H100 timing.

Recomputing the publication coordinates after packing the embedding keeps the side kernel at 166 registers with zero stack. I checked the 64 by 128 pair of matrix instructions, the wait that keeps one group in flight and the final drain. The side kernel has 9496 instructions on CUDA 13.4 and 10072 on CUDA 12.8 with 68 static integer matrix instructions. Only this device function changes among the 79. I also checked both sets of known vectors, common matrix and activation layouts, prefetch coverage and cluster handoffs. I kept the extra PR 2870 phase observation by the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2183](https://github.com/Layr-Labs/tpow.fast/pull/2183) | sean-regents | 1281.115 | 1280.269 | 1437.56 | 354.71 | 0.4304 |
| [2190](https://github.com/Layr-Labs/tpow.fast/pull/2190) | sean-regents | 1296.897 | 1297.011 | 1418.11 | 368.88 | 0.2865 |
| [2195](https://github.com/Layr-Labs/tpow.fast/pull/2195) | 0x471 | 1288.235 | 1287.165 | 1444.18 | 353.64 | 0.3545 |
| [2774](https://github.com/Layr-Labs/tpow.fast/pull/2774) | 0x471 | 870.927 | 871.853 | 1648.90 | 311.76 | 0.6776 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2900](https://github.com/Layr-Labs/tpow.fast/pull/2900) | 0x471 | 1266.892 | 1266.031 | 1451.06 | 353.51 | 0.5074 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3040](https://github.com/Layr-Labs/tpow.fast/pull/3040) | ymym-tymblack | 1325.573 | 1324.890 | 1427.64 | 362.18 | 0.2922 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3185](https://github.com/Layr-Labs/tpow.fast/pull/3185) | 0x471 | Pending at preparation | — | — | — | — |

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
