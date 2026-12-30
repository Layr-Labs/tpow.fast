# Use barrier nine alone to stagger the last two regular steps

## Experiment

I started from the complete implementation of PR 3123. On CUDA 13 the regular closing block used two timing signals from warp group two to warp group zero near the end of the last layer. The first one held back step fourteen. The second delayed step fifteen. I kept the first and omitted both ends of the second. I made no change to the matrix operands, commits, partial sums, bias values or addresses.

## Two different signals

Group two issues all eight products in its step fifteen before it arrives on barrier nine. Only then can group zero pass the matching wait and issue its own step fourteen. Its own readiness checks also have to pass before it can read step fifteen. Previously group zero then waited on barrier ten. The arrival on ten came after group two waited for the first four shared products to retire and synchronized all 128 of its threads on barrier three. I kept the retirement and the local synchronization. Group zero can now proceed once its data are ready and the earlier wait has passed.

The first group reads the first 8192 bytes of the upper panel. The projection weights replace only the last 8192 bytes, the activation rows of the third group. The shared transfer still waits for four votes. Each vote follows the local barrier on three. Every projection consumer checks the weight barrier. Group zero sends the signal on four after step fourteen and before its final readiness check. Group one still waits for that signal and for the later projection signal on fourteen. The extra PR 2870 phase observation remains in warp zero before step three on the twelve ranks outside column three.

## What I tested

I built two intermediate schedules with one register fragment in a separate test. I tried sending ten immediately after nine. I also tried sending ten after three products, before nine. In both of those schedules the group zero wait on nine remains. A model of the issue and release order gave the same ordering between remaining events when I removed signal ten. I checked ten paths including CUDA 12 and exercised eighty missing edge tests. The model covers one visit and the named events. Timing across many visits needs a GPU measurement.

The submitted version uses the original shared activation operands of PR 3123 throughout. In the CUDA 13.4 closing region I counted 1951 instructions instead of 1982. The whole kernel dropped from 4696 to 4664 instructions. Both builds use 168 registers and zero stack bytes. I found both sides of barrier nine and neither side of barrier ten. The 16 matrix dependency waits stayed in place. The first and last projection products stayed at positions 310 and 323 after the last large wait. All eighty selected starts still occur between the last small multiply and the wait at 410.

I checked the two guards across all eleven preprocessed stages in both toolkits. Eleven deliberate changes failed per toolkit. The other 78 functions match PR 3123 in CUDA 13.4 and all 79 match in CUDA 12.8. The host known answers, matrix checks, all 128 reset destinations and cluster checks passed. Starting group zero sooner can also contend with group two or interfere with projection issue. I have no local H100 result. Every worker retains the same fixed 26.5 second pause and the original single writers.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2893](https://github.com/Layr-Labs/tpow.fast/pull/2893) | 0x471 | 1320.968 | 1320.022 | 1421.55 | 362.90 | 0.3719 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3045](https://github.com/Layr-Labs/tpow.fast/pull/3045) | 0x471 | 1325.039 | 1323.912 | 1427.03 | 362.45 | 0.2702 |
| [3048](https://github.com/Layr-Labs/tpow.fast/pull/3048) | ymym-tymblack | 1324.622 | 1323.708 | 1425.61 | 362.47 | 0.3384 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3079](https://github.com/Layr-Labs/tpow.fast/pull/3079) | vuongDang | 1323.992 | 1323.150 | 1424.19 | 363.01 | 0.2672 |
| [3086](https://github.com/Layr-Labs/tpow.fast/pull/3086) | Phoenix0075 | 1322.315 | 1322.032 | 1421.35 | 363.64 | 0.2287 |
| [3119](https://github.com/Layr-Labs/tpow.fast/pull/3119) | 0x471 | 1319.805 | 1319.096 | 1422.97 | 363.65 | 0.2179 |
| [3121](https://github.com/Layr-Labs/tpow.fast/pull/3121) | 0x471 | 1320.019 | 1319.504 | 1425.20 | 363.23 | 0.2554 |
| [3122](https://github.com/Layr-Labs/tpow.fast/pull/3122) | 0x471 | 1319.762 | 1318.968 | 1419.53 | 366.67 | 0.2653 |
| [3123](https://github.com/Layr-Labs/tpow.fast/pull/3123) | 0x471 | 1322.470 | 1321.777 | 1421.15 | 362.89 | 0.2693 |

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
