# Use one row transfer on both opening layers with three pages per output strip

I kept the same fixed wait of 26.5 seconds before CUDA in every initialization including the warm-ups. PR 2828 permits a fixed delay within the 30 second limit. The limit for arranging the memory remains 1.5 seconds. There was no GPU available for local timing.

## Why these two changes

The handoff from the second layer to the third crosses the two halves of the main pipeline. Changing the page layout changes the producers as well as the consumers. The main opening kernel also controls activation and weight delivery across two layers, so a change to that kernel can obscure a small gain from the layout. My PR 2853 combined an earlier assignment with this placement. PR 2860 moved both opening layers to a different assignment with a common layout. Here I test whether that change carries over to the best measured placement.

## Rows and strips

In every large opening square, four ranks own inputs by row and four own weights by column. They exchange roles with the other eight ranks on alternate steps. Each row has a single 48 KiB activation transfer and each fresh weight column still has two 32 KiB transfers. Each rank joins its local consumers before acknowledging its row and column senders. A rank skips itself, leaving 24 remote returns and exactly three arrivals per active owner. The first two layers keep their different input maps and the same order of weight, two activations, weight in shared memory on the large squares.

Each regular output strip of the second layer now occupies three large pages. Neighboring strips share one six-handle group with a run of 64 pages per handle. Each of the three row groups steps by 128 MiB. Within a group the two sectors step by 16 KiB and the other panel steps by one MiB. The comparison build exchanges those distances. The third layer follows this order for both demand transfers and hints. The geometry keeps the number of transfers on the third layer fixed. It changes which pages the same requests touch.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2861](https://github.com/Layr-Labs/tpow.fast/pull/2861) | 0x471 | 1323.126 | 1322.097 | 1422.97 | 363.12 | 0.3147 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2852](https://github.com/Layr-Labs/tpow.fast/pull/2852) | 0x471 | 1323.883 | 1322.599 | 1423.38 | 363.03 | 0.3392 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2853](https://github.com/Layr-Labs/tpow.fast/pull/2853) | 0x471 | 1323.180 | 1321.968 | 1421.76 | 362.63 | 0.3808 |
| [2860](https://github.com/Layr-Labs/tpow.fast/pull/2860) | 0x471 | 1323.852 | 1322.469 | 1421.55 | 362.91 | 0.3269 |
| [2862](https://github.com/Layr-Labs/tpow.fast/pull/2862) | 0x471 | 1321.250 | 1320.475 | 1420.74 | 363.17 | 0.3840 |

## Verification

I checked the merge in both orders against the common parent on the source and expanded CUDA 13 branches. The other thirteen source files agree. Compared with PR 2860, both compilers give 73 identical device functions out of 79. The three writers and three readers change. The CUDA 13 opening square stays at 168 registers and 4192 instructions. Its closing counterpart uses 168 registers and 4784 instructions. The three readers match the PR 2850 layout after accounting for a shift of 352 bytes at 112 constant references. CUDA 13 has no local frames or spills. CUDA 12 retains the earlier 48 and 16 byte frames. The staged build matches all 79 local CUDA 12 functions.

I initialized the opening tables with distinct addresses before the return replay. I checked seven squares over six visits with sixteen steps each. That covers 10752 receiving stages, 16128 remote returns, 2240 retained panels and 1536 first-layer row requests for 18432 sectors. The tests exercise 1536 shared descriptor pairs, 16384 page labelings, 29884416 sector owners, 1572864 first-layer output and 786432 input writer vectors.

I also checked 15814656 activation sectors, 63258624 writer vectors, 10543104 demand requests and 11860992 prefetched sectors over 10296 strips with both placement labels. The checks include allocation order, supplemental endpoints and the single-writer rules for three distance matrices. Optimized and sanitized host replays agreed and each version rejected 150 independently compiled mutations. Those checks cannot establish GPU overlap, physical transfers or speed.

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
