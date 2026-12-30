# Issue the three future activation reads without a cache hint

## Experiment

I used the archived sources in PR 3090 as the control. Its official timing was pending at preparation. I checked the submission ID, public commit and source manifest before making this comparison.

In the three-dimensional prefetch in burst_x3 I removed the policy register, its construction, the cache_hint instruction qualifier and its operand. I left both the demand reads and the weight transfers alone. In PR 3053 the current third-layer inputs use evict_unchanged and the prefetched ones use evict_first. I am testing whether the unhinted form gives a cheaper path for these advisory requests.

The same three clusters prefetch the data for the following one, two and three steps at steps 0, 4, 8 and 12. I kept all addresses, predicates, tensor map properties, mbarriers and shared allocations. Neither the counts nor the destinations of the actual data transfers depend on this prefetch.

I checked 261 scored solver files from PR 2794 through PR 3087 inclusive. Of these, 190 define the enabled three-dimensional prefetch with evict_first, 46 define the enabled four-dimensional version, three use five dimensions and two combine four and five. All those prefetch helpers request evict_first. Seven files disable the burst flag and thirteen lack the helper. These are counts of source definitions. Some versions select different branches, and the counts alone cannot tell which hint is faster.

## Checks

Both CUDA versions expand the same address rules. I compared the complete implementation to PR 3053 and checked the absence of the policy in this helper, the unchanged consumer, the transfer shape, and the step and cluster expressions. The CPU test varies the strip direction and inverts the placement table. Across both configurations it checked 3953664 prefetch requests covering 11860992 blocks of 4096 bytes. Every address matched the corresponding future input. Each eligible block appeared once and no current burst step was counted as a future one. The two eight-unit host tests, the single-writer checks, the activation checks and the cluster tests passed.

On CUDA 13 only the main closing kernel changes instruction words. It has 4640 instructions with 168 registers and zero stack, compared with 4696 in PR 3053. Removing the hint from just the demand transfer instead gives 4680 and the same registers and stack. This static reduction cannot be read as a change in per-step time. In the repeated fourth layer region I counted 1980 instruction positions including 72 matrix operations and no local loads or stores in all three builds. On CUDA 12 the submitted version falls from 5040 to 4992 static instructions but stack usage rises from 8 to 24 bytes. I saw one local load and one local store in that repeated region there. The other 78 functions in both compilers match the control in instruction words.

The original phase waits, partial panels, signed matrix operations, worker protocol, and fixed 26.5 second wait in every worker are unchanged. Cache replacement is advisory and this experiment can also lose time through extra evictions. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2912](https://github.com/Layr-Labs/tpow.fast/pull/2912) | 0x471 | 1324.043 | 1322.352 | 1421.76 | 363.96 | 0.2730 |
| [2913](https://github.com/Layr-Labs/tpow.fast/pull/2913) | 0x471 | 1320.703 | 1319.936 | 1424.59 | 363.79 | 0.3738 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3090](https://github.com/Layr-Labs/tpow.fast/pull/3090) | 0x471 | Pending at preparation | — | — | — | — |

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
