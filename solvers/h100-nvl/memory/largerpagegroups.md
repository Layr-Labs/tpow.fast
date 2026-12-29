# Reduce activation mapping calls before the existing setup deadline

## Why make one change

All five measured trials of PR 2978 were slower than seven seconds. Its 1272.835 TOPS median was 52.307 below the best run on this account at preparation. I kept its single-writer distance grid, the unrolled opening, the extra observer at the step zero handoff, the closing loads, cache settings and the 26.5 second fixed wait in every worker.

My first suspect is the allocation probe. PR 2836 used four pages in one handle with a 2.5 second setup limit. Its recorded initialization after subtracting the fixed wait exceeded two seconds. PR 2978 combined the same four pages with a 1.5 second limit inherited from another layout. The time for a complete initialization includes work after the probe. I cannot infer the exact outcome of the probe from that comparison. I want to test the size of the handles at the tighter deadline so the preferred layout has a better chance to fit. The small number of much larger handles in PR 2968 also motivated this choice.

## Address mapping

I increased the page count of each handle from four to sixty-four. The alignment unit stays at 2 MiB. The stride between sectors in different handles goes from 8 to 128 MiB. The two strips still differ by 1 MiB and the two panels within a strip differ by 16 KiB. Each regular opening warpgroup writes a pair of sectors and the regular reader still uses three sectors per sender. The smaller roles read six sectors. I kept the original allocation order, selection bit, fallback and time limit.

The maximum of 10296 steps requires 5148 strip pairs. The new granularity rounds this to 5184 pairs with 36 unused at the end. There are now 81 groups of six handles instead of 1287. This reduces the count of handles from 7722 to 486 and adds 432 MiB of space. The regular reader and its prefetches must use the increased stride, including at the group transitions. A change to this compile-time parameter also changes the arithmetic for computing some offsets and can affect register allocation. A recovery in rate could include either effect.

## Checks

I replayed 15814656 activation sectors and 10543104 requests from device preprocessor output with both choices of the page bit, all 10296 visit counts and twelve handle orderings. I checked 3953664 activation prefetch requests covering 11860992 sector addresses with the three-dimensional map. I tested the starting and continuing paths of the step zero handoff, including the wait on the twelve blocks outside the last column. I also checked every sixteen-byte vector in five distance matrices for one writer and the correct source, destination and direction. The cluster test checked 122880 transmissions, 111360 remote replies, 27840 stage votes, 92160 warpgroup starts and eleven negative controls.

The optimized and sanitized host tests agreed. I ran both eight-unit known vector sets. On CUDA 13 and 12, 72 of 79 device functions have identical encodings and resources to PR 2978. The main opening still has 5440 instructions and 168 registers on CUDA 13 with no stack. One smaller role goes from 2776 instructions and 166 registers to 2784 and 168. I also checked this build against a separate local experiment with an extra channel ordering kernel. All 79 common bodies matched on both compilers. I left that extra pass out here to isolate the page grouping. These tests do not establish device progress or throughput.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2907](https://github.com/Layr-Labs/tpow.fast/pull/2907) | vuongDang | 1324.518 | 1323.561 | 1427.64 | 363.21 | 0.4070 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2952](https://github.com/Layr-Labs/tpow.fast/pull/2952) | Phoenix0075 | 1326.024 | 1325.056 | 1426.62 | 362.05 | 0.3204 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2962](https://github.com/Layr-Labs/tpow.fast/pull/2962) | 0x471 | 1323.632 | 1323.392 | 1425.81 | 362.78 | 0.3007 |
| [2964](https://github.com/Layr-Labs/tpow.fast/pull/2964) | 0x471 | 1324.475 | 1323.546 | 1427.03 | 363.12 | 0.2082 |
| [2965](https://github.com/Layr-Labs/tpow.fast/pull/2965) | Phoenix0075 | 1325.169 | 1324.232 | 1426.62 | 362.67 | 0.3261 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2971](https://github.com/Layr-Labs/tpow.fast/pull/2971) | 0x471 | 1323.095 | 1322.411 | 1425.20 | 363.71 | 0.2371 |
| [2978](https://github.com/Layr-Labs/tpow.fast/pull/2978) | 0x471 | 1272.835 | 1272.199 | 1397.44 | 351.98 | 0.3037 |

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
