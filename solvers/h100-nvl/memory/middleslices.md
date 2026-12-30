# Exchange only the two middle K slices in one opening group

## Experiment

Starting with all fourteen implementation files of PR 3053, I changed only the matrix address advances in group one on the regular four by four opening tiles in CUDA 13. The eight signed products now use slices 0, 1, 2, 4, 3, 5, 6, 7. Both other groups still use 0 through 7 in order. All barrier operations, step boundaries, postprocessing, movement of inputs into shared memory and work on the closing layers retain their original definitions.

I took the idea of changing direction in a single group from akki-rock05 PR 2593. In PR 3151 I compiled a reversal of the entire inner range. PR 3151 was still validating at preparation. I based this comparison on the compiled code. This test exchanges only the final slice of the first panel and the initial slice of the second. It needs no initial displacement. Both the start and the end of each batch retain their normal addresses.

## Scope of the hypothesis

Each of the three groups uses distinct rows of activations and the same weight tile. I examined the number of adjacent weight indices that could match, under simplified interleavings. For a common width of one, two, four or eight matrix products per turn I counted equal pairs in a sequence of 24 products. There are 138 adjacent pairs across all six group orders. The full reversal in PR 3151 gives 36, 4, 4 and 8 matches respectively. The original gives 96, 0, 0 and 0. Exchanging the middle slices gives 84, 4, 4 and 0.

I enumerated all 40320 permutations of the middle group. For each permutation I checked the count computed from a table of neighboring pairs against direct construction of all 24 sequences. There are 666 distinct score vectors. The single middle swap is one of 202 permutations for which no other permutation equals or exceeds every count and improves at least one. Actual hardware can issue groups unevenly and may gain nothing from weight adjacency. The model motivates an experiment without predicting a throughput gain.

## Addresses and arithmetic

Counting in units of sixteen bytes, activation slice three starts at 258, slice four at 3584. Weight slice three starts at 1536 and slice four at 3584. I replaced the advance into slice three by the distance from slice two to four, 3328 and 2560 respectively. Then the updates are minus 3326 and minus 2048, followed by 3328 and 2560 again. These take the descriptors from slice four to three and then three to five. All other differences stay fixed. All lanes within the group take the same path.

Within each step this traverses every original pair once. The starting offset plus the greatest possible absolute sum of 4096 signed byte products is 69894144, so integer order is immaterial. I matched the sixteen preprocessed copies, evaluated the address arithmetic on the CPU and checked the full descriptors against an independent byte layout. For each variant and toolkit the check covered 96 pairs and 408 signed dot products. It rejected each of four deliberately changed CUDA 13 offsets per variant.

## Compiled results

In CUDA 13.4 the opening function has 4120 instructions and uses 167 registers with zero stack. PR 3053 has 4096 and 167. The loops containing 80 and 48 matrix instructions rose from 1813 and 1386 instructions to 1822 and 1395. The comparison build that exchanges only the last two slices has the same counts. For both builds the checker caught all 72 mutations of compiled wait levels and synchronization counts in each listing. The other 78 functions match PR 3053 in CUDA 13.4. All 79 match in CUDA 12.8.

Both variants passed host vectors, matrix layout, writer and cluster checks. Warp zero still performs the additional phase observation from PR 2870. Every worker retains the fixed 26.5 second initialization wait. No local H100 timing is available.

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
| [3151](https://github.com/Layr-Labs/tpow.fast/pull/3151) | 0x471 | Pending at preparation | — | — | — | — |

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
