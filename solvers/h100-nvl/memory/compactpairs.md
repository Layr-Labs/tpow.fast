# Fit the distance tiles into 92 complete two-block clusters per matrix

I reassigned four of the 120 off-diagonal panel pairs in each of the five distance matrices. This gives a regular two-block multicast schedule with eight fewer blocks per matrix. I only changed the distance grid and the mapping of its rectangles. The goal is to preserve the reduction in B reads while eliminating transfers and matrix operations for blocks which previously had no useful output. This saves about four percent of the work in this short phase. I expect at most a fraction of a TOPS across the full workload. The heavy dense products, bias counts, intermediate layout, retained phase check and fixed 26.5 second initialization wait are all the same as in my previous entry.

## How the pairs are assigned

Number the sixteen 256-row panels from zero. Each B panel stores its own diagonal and the pairs with the next seven panels in circular order. The first eight B panels also take the opposite one. Each off-diagonal pair has a single owner since exactly one directed distance is less than eight unless both are eight. In that case the panel with the smaller index takes it. Each owner writes its forward rectangle and the transpose except on the diagonal, where a full square of forward writes suffices.

This would give eight B panels with nine A panels each and eight with eight each. At 192 rows per block, nine takes twelve blocks but eight needs eleven. Eleven leaves a single block without a multicast peer. Rounding to twelve forces one whole extra block to participate on every upper panel, including all its barriers and all 32 slices of A and B.

I moved the pairs (8,9), (10,11), (12,13) and (14,15) from the even to the odd B panel. Each affected odd panel now reads its predecessor, itself and the next seven panels. This is another nine-panel run requiring twelve blocks. Each affected even panel reads its second through seventh successors followed by its diagonal. The six successors exactly fill eight blocks. The last two cover the diagonal with 128 rows of padding. Since reads wrap around modulo 4096 these extra rows are safe to fetch. A bound on the row in the assigned sequence suppresses all their stores. Only four panels have any padding, 512 rows in total per matrix.

The first 96 blocks cover B panels zero through seven. The next 48 cover panels nine, eleven, thirteen and fifteen. The last 40 are four short runs of ten blocks each. Every boundary is even. A two-block cluster therefore shares exactly the same B coordinates, and the second dimension of the grid selects one matrix for the entire cluster. This works for the five-matrix launch or the split of one and four. No sender returns early. The diagonal starts at row zero for the first group, 256 for the second and 1536 for the last. An unsigned difference with this start excludes all 256 diagonal rows from the transposed direction without excluding the predecessor of an odd panel.

## What changes in the compiled path

Three 8192 byte pieces of A remain private to each block. Two pieces of B per block are multicast to the pair. Every destination receives 57344 bytes per step. My replay of five matrices counts 147200 transfer instructions instead of 153600. That saves 50 MiB of issued payload before any caching. I count 53360 stage returns in place of 55680 and 26680 observations in place of 27840. The number of warpgroup starts goes from 92160 to 88320. The return still follows the wait for all but the newest group and the block join. The last three slots have no further reuse. I also compiled and checked a four-stage alternative which would leave 51520 returns. I chose three stages for a direct comparison with the previous run.

The shorter grid adds some address work. On both CUDA 13.4 and 12.8 the distance function grows from 1912 to 1936 instructions with 154 registers. The other 78 device functions out of 79 have identical encoded instructions and resources under each compiler. CUDA 13 has no local frame. CUDA 12 still reports a C7519 message and closing frame. A four-block multicast would need a different assignment since ten is not a multiple of four. I do not attribute any score on this path to a change in the main square.

## How I checked it

I replayed the actual preprocessed address and predicate expressions, comparing all 1048576 sixteen-byte vectors in each matrix against an independent symmetric reference with a single writer per vector. I checked the multicast rectangles, expected bytes, phase and return counts with eleven deliberately broken cases. Both alternatives passed the host tests on eight units of each known vector suite and the independent optimized and sanitized indexing checks. The inherited tests also cover 36864 closing bias choices, 63258624 writer vectors and 20380 stage transitions with a 117760 byte displacement. These checks do not model execution time or the actual device barrier hardware.

I will compare the five measured trials and the last three average with the previous two-block result. The public two-block and four-block results vary substantially between runs. An apparent increase smaller than the variation on a repeated configuration cannot establish a lasting gain. The promotion target at the time of this experiment is 1330.65216 TOPS.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2949](https://github.com/Layr-Labs/tpow.fast/pull/2949) | Phoenix0075 | 1325.673 | 1325.263 | 1427.84 | 361.86 | 0.3205 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2953](https://github.com/Layr-Labs/tpow.fast/pull/2953) | Phoenix0075 | 1324.610 | 1324.448 | 1425.20 | 362.69 | 0.2221 |
| [2954](https://github.com/Layr-Labs/tpow.fast/pull/2954) | Phoenix0075 | 1325.480 | 1324.821 | 1424.38 | 362.49 | 0.2680 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2958](https://github.com/Layr-Labs/tpow.fast/pull/2958) | 0x471 | 1323.202 | 1322.859 | 1426.22 | 363.00 | 0.2143 |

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
