# Reverse the eight K slices in one opening warpgroup

## Experiment

Starting with all fourteen implementation files of PR 3053, I changed the order of the eight signed matrix products in one warpgroup. Groups zero and two keep their normal order. Group one starts at the end of the second panel and walks back to the first slice of the first panel. This applies to the regular four by four opening tiles in CUDA 13. The routing, timing samples, handoff after each step and entire closing kernel retain their original definitions.

I took the idea from akki-rock05 in PR 2593. That solver used predicated assembly for the address updates and covered both pairs of hidden layers. Here the direction selects ordinary signed increments for the existing advance_ss helper at each of the three types of boundary. This keeps the original descriptor additions and isolates the direction change to the opening pair of layers.

## Why measure this order

The three groups read different rows of activations and the same weight tile. If the hardware issues a run of eight products from a single group, the final weight slice used by group zero is also the first used by group one. The same holds for the other end when group two follows group one. Whether this happens often enough to help is unknown.

I counted neighboring equal weight slices for a simplified model with all six possible group orders, eight products per group and a common number of products issued per turn. There are 138 adjacent pairs across six sequences. For one, two, four or eight products per turn the original order gives 96, 0, 0 and 0 matches respectively. Reversal gives 36, 4, 4 and 8. This loses many matches if the hardware interleaves one product at a time. Also, the model cannot tell us whether any match reduces work inside the hardware. I use it to identify competing predictions before measuring.

## Exactness

In units of sixteen bytes the first descriptor advances by 2, 254, 2, 3326, 2, 254 and 2. The second advances by 512 except for the middle increment of 2048. The end offsets are 3842 and 5120. Since the increments are symmetric, negating them from those endpoints traverses exactly the original pairs in reverse. Each slice of 32 K values appears once, paired with the same weights. The initial offset plus the largest possible absolute sum of 4096 signed products fits in 32 bits. No change in precision, saturation or conversion is needed.

I checked all sixteen copies of the preprocessed step. I also ran the descriptor arithmetic from them on the CPU and compared the two full addresses against an independent byte layout for every group, both buffers and both choices of the routing condition. Each variant and toolkit covered 96 pairs and 408 signed dot products including extreme inputs. The checker caught all eight corrupted direction offsets in each CUDA 13 variant.

## Compiled results

The large opening function in CUDA 13.4 has 4176 static instructions and uses 168 registers with zero stack. PR 3053 has 4096 and 167. The two loops containing 80 and 48 matrix instructions rose from 1813 and 1386 instructions to 1840 and 1428. The version that reverses group two instead has 4184 instructions with the same registers and stack. Both variants keep the original 24 wait sites across the loops and passed 72 negative checks per listing for wait levels and participation counts.

All 78 other functions match PR 3053 in CUDA 13.4. All 79 match in CUDA 12.8. Both variants passed the local host vectors, matrix layout, writer and cluster checks. Warp zero still performs the additional observation from PR 2870. Every worker retains the fixed 26.5 second initialization wait. No local H100 timing is available.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2593](https://github.com/Layr-Labs/tpow.fast/pull/2593) | akki-rock05 | 1308.912 | 1309.369 | 1413.24 | 363.57 | 0.2349 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3147](https://github.com/Layr-Labs/tpow.fast/pull/3147) | 0x471 | 1295.665 | 1295.327 | 1431.89 | 368.36 | 0.3701 |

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
