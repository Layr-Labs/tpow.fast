# Use both first layer output publications to release the input

## Experiment

I used the three-half input layout of my PR 3181, which was still validating at preparation. The first eight steps alternate between two sets of input addresses. The second eight steps use the same addresses on every visit. I kept the original mapping of the second and later layers. Step numbers start at zero.

Each first layer block in PR 3181 uses the second warp to observe the last transfer during step 14. It then sends one release per visit. All 32 releases per row pair must be visible before the embedding overwrites the second half of that input. There is also a publication after the first layer writes its output. I use that publication to remove the dedicated input release and the extra step 14 observation altogether.

## Dependencies

On visit i greater than zero, the embedding can write the first half using alternate storage. The first layer can begin its step zero with that half alone. After the step zero batch, the block publishes the previous output. All threads have finished reading the input of the previous visit. The block meets at barrier five and thread 32 adds three to the row counter with release ordering.

Each row starts at 64 times the prior visit index. Its sixteen blocks contribute 48 before the second layer can return the remaining 16. The threshold is therefore 64 times i minus 16. I use an unsigned greater than or equal comparison since the second layer may already have returned some of its votes.

The two embedding groups use threads zero and 128 to acquire one row each. They use the two existing first layer output counters spaced 32 words apart. All 256 writing threads meet at their own barrier after these checks. This happens before the first store of the second half. That check also protects the first half when the producer next returns to those addresses. I retained the ordinary final input observations by the issue warp and by every other warp.

There are 658944 fewer explicit input returns per 10296 visits. The risk is that publication can come later than the previous step 14 release. I checked ten dependency graphs and all 10295 transitions in the row counters. Twenty negative tests cover cycles, missing readers, incorrect thresholds and other errors. The C++ replay uses the same three-half placement and checks all 256 combinations of page orientations.

## Compiled result

Against the three-half input control two of 79 functions changed. The opening square lost 40 static instructions on each toolkit and three phase checks including their retry paths. With CUDA 13.4 the embedding function went from 8784 to 8776 instructions. CUDA 12.8 retained 9344. Both functions have 168 registers and zero stack on CUDA 13.4.

I checked the two toolkit listings, the active source changes, the known vectors, matrix and activation addresses, prefetch coverage and cluster handoffs. I kept the PR 2870 phase observation in the elected lane of warp zero before issuing step three on the twelve ranks outside column three. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 timing.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2078](https://github.com/Layr-Labs/tpow.fast/pull/2078) | espitau | 1314.287 | 1312.678 | 1414.05 | 364.96 | 0.5390 |
| [2467](https://github.com/Layr-Labs/tpow.fast/pull/2467) | akki-rock05 | 1313.608 | 1313.577 | 1419.32 | 365.64 | 0.4653 |
| [2545](https://github.com/Layr-Labs/tpow.fast/pull/2545) | 0x471 | 1311.770 | 1311.944 | 1411.62 | 365.38 | 0.2922 |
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
| [3157](https://github.com/Layr-Labs/tpow.fast/pull/3157) | jrusakie | 1324.682 | 1324.162 | 1427.03 | 362.56 | 0.2587 |
| [3176](https://github.com/Layr-Labs/tpow.fast/pull/3176) | 0x471 | 1310.814 | 1310.368 | 1428.85 | 365.91 | 0.2514 |
| [3180](https://github.com/Layr-Labs/tpow.fast/pull/3180) | 0x471 | 1324.234 | 1323.396 | 1427.84 | 362.85 | 0.2546 |
| [3181](https://github.com/Layr-Labs/tpow.fast/pull/3181) | 0x471 | Pending at preparation | — | — | — | — |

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
