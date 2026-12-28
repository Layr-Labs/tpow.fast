# Fetch a full activation panel from one row descriptor

I kept the same fixed 26.5 second sleep before CUDA in every worker as PR 2794. PR 2828 permits this within the existing 30 second initialization limit. The placement allowance remains 1.5 seconds and handle size remains 64 pages. I have no local GPU measurements.

## Packing three groups

The second layer reads a pair of 128-channel panels from a ring. For a panel of 192 rows, the original places two groups of 64 rows at a common base and a third elsewhere. Each group consists of two 4 KiB sectors. The middle and side loaders issue a transfer for 16 KiB and one for 8 KiB. I wanted to request all 24 KiB together without changing which data a lane consumes.

I first tried holding the distance between sectors at four and the distance between the two panels at 64 sectors. That limited the available starts on pages containing the input. I then searched sector distances one through eight and panel distances one through 399, with an independent spacing for the groups. I required twelve distinct sectors with the intended placement label and no overlap with either the input or another pair. My greedy search scans possible starts in ascending order. Other packing algorithms might produce more options.

The selected sectors are 0, 6, 20, 26, 40 and 46 relative to the pair base. Add 256 for the second panel. The page label test takes the parity of the sector index masked by 0xab. For each of the two labels there are six usable starts on each of the eight shared pages and eight on each of the remaining five. That gives the necessary 88 pairs, four rows of 22. The first 48 pairs in column-major order rotate over the eight shared pages and the other 40 over the five dedicated pages. The ten pairs retained between turns and the six new pairs use their prior logical indices. All starts are precomputed.

## Producer and readers

The first layer now shares only one location per turn parity for the three groups of a panel. Each warpgroup starts 81920 bytes after its predecessor. The new sector distance is 24576 bytes and the second panel starts one MiB after the first. I dropped the extra 88-entry table and kept the stores vectorized.

The four-dimensional byte map spans 128 by 32 elements per sector. A box extent of seven and a traversal stride of six on the sector axis select offsets zero and six. The last axis advances by 81920 bytes per group. I keep three descriptors for two, one and three groups respectively. The main four-column clusters still split a panel between two senders, at offsets zero and 40. In a two-column cluster each block sends a whole panel in one call. My local control uses the same placement and two calls even on the two-column clusters. Destination addresses and expected byte counts at the barriers are unchanged.

For the repeated groups of 39 grids and the smaller group of 18, the opening wave has 87120 regular visits. Sixteen steps on eight middle blocks and eight regular side blocks would save 22302720 activation transfer instructions. This estimate excludes the tail, counts dynamic requests and assumes that schedule. The same number of payload bytes is requested. The spacing may affect locality, and the changed address calculation also affects the larger clusters. A lower instruction count alone cannot show whether the run is faster.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2839](https://github.com/Layr-Labs/tpow.fast/pull/2839) | 0x471 | 1322.740 | 1321.935 | 1422.97 | 362.38 | 0.2719 |
| [2840](https://github.com/Layr-Labs/tpow.fast/pull/2840) | 0x471 | 1323.647 | 1322.589 | 1424.19 | 363.27 | 0.3641 |
| [2844](https://github.com/Layr-Labs/tpow.fast/pull/2844) | 0x471 | 1322.569 | 1321.891 | 1420.54 | 363.16 | 0.2941 |

## Verification

Both versions built for sm_90a with CUDA 13.4 and 12.8. For each toolkit 60 of 79 device functions match the reference by instruction encoding. Fifteen more differ in 270 constants that all moved down by exactly 352 bytes after the removal of the extra table. The other changes are the unique distance stores and three opening kernels. The two versions agree in 77 functions. Under CUDA 13 the middle and side kernels have nine four-dimensional multicast load sites each, down from 18. The primary kernel keeps eleven sites and grows from 4096 to 4128 instructions. There were no CUDA 13 spills or stack frames. The CUDA 12 build still has two small stack frames.

I tested 16384 page labelings, 29884416 sector ownership checks and the exact positions of 1572864 intermediate and 786432 input writer vectors. The replay also covers 15814656 activation sectors for the later layers, 12 page maps, 10296 lengths and one writer per vector for three synthetic tables. Optimized C++ and the address and undefined behavior sanitizers agreed. I compiled and rejected 68 separate injected faults per version. The host replay cannot establish the behavior of asynchronous multicast hardware. Full correctness and throughput still require an official run.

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
