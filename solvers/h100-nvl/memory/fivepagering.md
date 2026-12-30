# Balance all twenty-two activation panel positions across five pages

## Experiment

I used PR 3053 with independent 8 KiB projection weight transfers. This control matches all 79 local CUDA 13.4 functions of my PR 3022. I kept the original host allocation order of PR 3053 without the extra grouping in PR 3022.

The first hidden layer writes a ring that the second layer reads. Its five pages each have 32 positions for a group of eight sectors. The existing placement can put all six groups belonging to one pair of panels on the same page. I wanted to see if distributing them over all five pages would help when neighboring requests arrive close together. This may also increase pressure on address translation.

## Placement

Each of 22 logical positions in the ring occupies six groups across the four row groups. The first 128 rows of two neighboring 192-row tiles take two groups and their last 64 rows share a third. The other two row groups use three more. Sixteen consecutive positions are active at once. Odd visits use the first sixteen and even visits the last sixteen. That gives 96 active groups and 60 in common.

I tested all 10240 permutations of the form (a times k plus b) modulo 160 with a relatively prime to 160. For the 132 groups in use, I compared the distribution of each panel pair, both visits and the complete ring. I chose the first of 50 ties by coefficient order. It multiplies k by 31 and adds seven before taking the remainder. The map is fixed. The search is offline.

All 22 panel pairs have counts 2,1,1,1,1 in some order across the five pages. The busiest page for a whole visit drops from 32 groups to 20. Both visits now have one page with 20 groups and four with 19. The union changes from 32,32,32,32,4 to 27,26,27,26,26. Each largest count achieves the lower bound from dividing by five and rounding up. These are counts of groups by page. They do not measure throughput or predict the actual cache hit rate.

## Verification

The change is in the host loop that forms the two constant tables. I compared the revised CUDA 13.4 and 12.8 functions against my control, and against PR 3022. In each comparison all 79 device functions match in instruction encodings and resources. The compiled host address helper grows from 31 to 42 instructions including the return. I checked its two call sites and replayed the arithmetic for all 132 group indices and all 32 choices of page polarity. This checked 4224 results per listing. The same test rejected three different wrong starting positions in each new listing.

A separate C++ test covered 1056 sectors of 4096 bytes in each map. Both visits read 768 sectors and share 480. I checked the home half for every sector and verified the expected group and row for each of the 88 entries of both tables. Normal and sanitized builds each rejected 576 table and window corruptions across the two layouts. I also ran both sets of eight host vectors, the matrix and activation checks, the prefetch tests and the cluster handoff tests. I checked the alternative projection addresses of PR 3165 in a separate build.

The elected lane of warp zero retains the additional phase observation from PR 2870. Every worker keeps the same fixed wait of 26.5 seconds before CUDA initialization. There is no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2980](https://github.com/Layr-Labs/tpow.fast/pull/2980) | ymym-tymblack | 1325.255 | 1323.920 | 1425.41 | 362.51 | 0.2282 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2983](https://github.com/Layr-Labs/tpow.fast/pull/2983) | ymym-tymblack | 1324.602 | 1324.045 | 1424.80 | 362.29 | 0.3134 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3165](https://github.com/Layr-Labs/tpow.fast/pull/3165) | jrusakie | 1326.652 | 1325.368 | 1425.81 | 362.33 | 0.3695 |
| [3166](https://github.com/Layr-Labs/tpow.fast/pull/3166) | 0x471 | 1322.407 | 1321.939 | 1424.39 | 362.99 | 0.2589 |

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
