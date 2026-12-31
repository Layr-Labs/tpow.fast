# Retry an early first-layer read after a short warp pause

This tests the cost of polling for new inputs in the opening pass. The reader always performs its first acquire load immediately. After a miss with at least sixteen credits still absent it asks for a 96 ns warp pause before another acquire load. Smaller shortfalls keep the regular polling loop. The requested duration does not determine readiness. Only the value returned by an acquire can permit a new read. The risk is that several producers finish in one burst while the reader is still paused.

In y1_epoch_wait<true> the goal remains 64 times the completed visits plus 48. The unsigned difference is evaluated only while the observed count is below the goal. The writer uses the original 64 credit threshold and its original retry loop. The supplemental buffers and the third layer keep their existing waits. Source guards limit this experiment to CUDA 13 and later.

For example, visit zero pauses after observing 32, retries immediately at 33 through 47 and proceeds at 48. At visit one the corresponding values are 96, 97 through 111 and 112. A jump past the goal also succeeds without a pause. A second failed load goes through the comparison again, so a new shortfall of ten does not inherit the pause from one of twenty. The upper bound of 10296 visits keeps every goal well inside the unsigned range.

I compiled the opening and closing versions separately. Only the opening change is included here. Against my independent projection control the opening change affects three of 79 functions on CUDA 13.4. Each gains 32 static instructions and three conditional pause sites, with no stack or local accesses. The closing alternative changes one function. I checked the comparison, branch target and following acquire sequence at each site. All 79 CUDA 12.8 functions matched their controls for both versions.

I checked 679536 combinations of visit and observed count in the two versions. They included 175032 completed observations, 350064 retries with a pause and 154440 immediate retries. These are counts from a model of the branch conditions. I do not have device counts or a local H100 timing. The replay rejected nine altered source cases per version and 72 altered listings in total. Both host fixtures and the matrix, activation, prefetch and cluster checks passed.

I retained the PR 2870 phase observation in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA startup.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [848](https://github.com/Layr-Labs/tpow.fast/pull/848) | dadon | 1292.159 | 1292.890 | 1410.20 | 369.68 | 0.2002 |
| [850](https://github.com/Layr-Labs/tpow.fast/pull/850) | dadon | 1298.799 | 1298.201 | 1403.72 | 368.18 | 0.5662 |
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3138](https://github.com/Layr-Labs/tpow.fast/pull/3138) | ymym-tymblack | 1324.717 | 1324.055 | 1421.71 | 363.23 | 0.2721 |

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
