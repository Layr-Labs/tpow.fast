# Combine full second-layer panels with three pages per output strip

This trial keeps the fixed 26.5 second wait before CUDA in every worker, including both warm-ups. PR 2828 permits an identical fixed wait inside the 30 second initialization limit. The placement allowance is still 1.5 seconds and each handle still has 64 pages. I have no local GPU timing.

## Why these two changes

In PR 2848 I changed how each second-layer block receives its activations. In PR 2850 I separately changed where the second layer writes its output. Here I use both. They share three device functions and leave the matrix operation counts unchanged. A change to how the inputs arrive could show up in the time available for the output transfers. A faster second layer might also run into a limit set by the first layer. This is a joint test. The changes do not imply additive gains.

PR 2848 began its measured trials at 38, 39, 40, 41 and 41 degrees. In PR 2850 those numbers were 38, 40, 41, 42 and 43. The same wait therefore leaves enough variation that a small difference in medians is hard to interpret. Both results were below the required 1330.65216 TOPS. The last three mean is a secondary diagnostic. It does not enter the official score.

## Input and release

For the second-layer input, each 24 KiB panel uses three groups of 64 rows separated by 80 KiB. A group has two 4 KiB sectors separated by 24 KiB. The four by four cluster can therefore load a whole panel in one call. On each fresh step the low row bit selects the weight panel and the high column bit selects the activation panel. The second physical rank bit determines whether a block loads weights or activations in each slot. Each recipient gets the same 48 KiB of input and 64 KiB of weights as before. On a retained step only the activations travel. The local join and three remote returns protect the next overwrite. Smaller clusters keep the full-panel inputs from PR 2847.

## Output and subsequent reads

Each second-layer output strip spans three 2 MiB pages in consecutive 128 MiB handles. A strip pair has six handles, with the low bit of the strip number selecting which triple to use. Each group writes two sectors 16 KiB apart in one page and each second panel begins one MiB after the first. The writer addresses the midpoint and applies signed offsets. A local comparison keeps the two distances in reverse order. Both distances leave the bits used for placement intact.

On the third layer the square reads each panel as two groups on one block and a single group on another. Their sizes are 16 and 8 KiB. The middle and side read all three at once. The burst prefetch uses the same four-dimensional maps and addresses. The new reader can put more work on one sender and uses an extra coordinate in each map. Even if it reduces translation pressure the end-to-end change could lose throughput.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2851](https://github.com/Layr-Labs/tpow.fast/pull/2851) | 0x471 | 1322.400 | 1321.401 | 1422.16 | 363.24 | 0.3354 |
| [2852](https://github.com/Layr-Labs/tpow.fast/pull/2852) | 0x471 | 1323.883 | 1322.599 | 1423.38 | 363.03 | 0.3392 |

## Verification

I verified the manifests for both parents and used their exact shared basis for the merge. Both merge orders give identical output in the CUDA source and each expanded CUDA 13 branch. All 13 sibling files match. The two versions differ by one sector-distance selector.

Compared with PR 2848, 73 of 79 device functions are identical on each compiler. The three writers and three readers change. For CUDA 13 the opening square uses 168 registers and 4040 instructions instead of 4048. The closing square still uses 168 registers but grows from 4680 to 4784 instructions. The three readers match the corresponding PR 2850 build after accounting for 112 constant references that move down by 352 bytes because PR 2847 removed the tail table. I checked every such reference. All 39 changed demand sites and five prefetch sites use the new dimensionality. The matrix and synchronization instruction counts agree with the reference. The CUDA 13 build has no local frames or spills. The older compiler retains two small frames. The staged CUDA 12 build matches the local one in all 79 functions.

I initialized the two opening lookup tables with distinct addresses before the return replay. The checker covers 4608 receiving stages, 13824 remote returns, 960 retained panels, 16384 page labelings, 29884416 sector owners and 2359296 first-layer input and output writer vectors. The closing checks cover 15814656 sectors, 63258624 writer vectors and 11860992 prefetched sectors over 10296 strips with both placement labels. They also check the allocation order, the supplemental endpoints and the single-writer rules for three distance matrices. Optimized and sanitized host replays agreed. Both variants rejected 104 independent compiled mutations. Those checks cannot establish GPU overlap, physical transfers or speed.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
