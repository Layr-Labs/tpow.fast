# Split after product five at the close and let step zero issue together

I combined the step fifteen split after five products in PR 3054 with the single step zero batch I tested in PR 3122. The two issue stops control different schedule boundaries. Bringing the remaining three large products of group one behind the projection of group two may shift work across that boundary without an extra commit in step zero. I wanted to measure these choices together.

In the regular CUDA 13 fourth layer the step fifteen batch boundaries become four, five and eight. Group two still signals barrier 14 after issuing its projection. Group one waits there just after the commit of product five. Both retain the same two-group waits where the first four products must have retired before reusing data. The lower-panel votes, prior step fourteen signals and step one panel readiness checks remain intact.

Group one does not signal barrier 15 at the end of the visit. Group two does not wait there in step zero. All three groups commit the full eight step zero products together. Groups zero and one drain that batch before releasing the stage. Group two still carries it to the next step, where two later commits and a two-group wait retire step zero before release. I kept the original checks for the next projection transfer.

I reproduced all fourteen files of my PR 3122 implementation locally as a control. Comparing the selected dependency graphs at 10296 visits gave 700126 events and 833965 edges each with a complete order. Each rejected 27 bad orders. The source checks cover eleven stage expansions, both toolkit versions and seventeen deliberate changes per build. Neither graph nor instruction count predicts the measured time.

The compiled CUDA 13.4 closing loop has 1971 instruction slots with either split. I checked every marked matrix commit and dependency wait, the missing pair on 15 and the one-product change in the wait position on 14. The check detected 31 altered listings per version. The regular square uses 168 registers and zero stack bytes. This is the only one of 79 functions changed against PR 3053. All 79 CUDA 12.8 functions matched. I checked host fixtures, optimized and sanitized replays and cluster protocols.

I retained the extra PR 2870 phase observation on the twelve ranks outside column three, the single-writer rules and the fixed 26.5-second wait before CUDA startup for every worker. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2872](https://github.com/Layr-Labs/tpow.fast/pull/2872) | 0x471 | 1321.292 | 1320.360 | 1421.35 | 363.78 | 0.3167 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3054](https://github.com/Layr-Labs/tpow.fast/pull/3054) | Phoenix0075 | 1325.545 | 1323.789 | 1426.62 | 362.46 | 0.3083 |
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | 1319.805 | 1319.096 | 1422.97 | 363.65 | 0.2179 |
| [3122](https://github.com/Layr-Labs/tpow.fast/pull/3122) | 0x471 | 1319.762 | 1318.968 | 1419.53 | 366.67 | 0.2653 |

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
