# Send the two input returns after the corresponding first layer matrix batches

## Experiment

I used the original input publisher and the allocation order of PR 3053 with independent 8 KiB projection weight transfers. This control gives the same 79 CUDA 13.4 functions as my PR 3022. The edit only changes the first layer in the regular opening square.

The original input buffer is reused in two halves. There are four sweeps of the input publisher in a visit and two publications per sweep. The first warp handles the publication polls. The second warp returns storage after the first eight input steps and again after the second eight. In my control the elected lane of that warp waits during steps 6 and 14 for the following transfer and sends the return then. It also executes the normal wait for each of those transfers at steps 7 and 15. Step numbers count from zero.

I kept the normal observations. I moved the two releases to the same lane after issuing the integer matrix batches at steps 7 and 15. Both steps use slot one with phase one. At step 15 the special path for the elected lane of warp zero does not apply to the elected lane of warp one. I wanted to eliminate two waits and overlap the releases with work already issued. The risk is that the publisher needs to reuse the region before it receives the later return.

## Handoff

For the active front square there are eight publications per row pair in a visit. The original half number was the publication number divided by four. At step 6 or 14 that gives twice the visit number plus zero or one respectively. At steps 7 and 15 I compute the same number directly. I kept the row pair and the release addition.

The publisher needs exactly 32 reader contributions for each row pair before overwriting a half. The poll at step 6 concerns the second half of the current visit. The poll at step 14 concerns the first half of the next visit. That first half can be produced using the return at step 7. The second half of the next visit waits for the return at step 15. I tested this order across eight successive halves. Forcing the last input of a half to depend on its own return creates a cycle in the model.

I checked 10543104 input steps, 1317888 individual returns and 41180 groups of 32 before reuse. The test uses the schedule header and checks the panel order, odd visits, flag indices, counts, and the slot and phase of each return. Six injected changes are detected in optimized and sanitizer runs.

## Compiled result

I also tried returning immediately before the corresponding matrix batches. Across both toolkits the two positions have zero or eight integer matrix instructions respectively between the observed phase and each release. The listing check caught thirty individual changes per build for the version here. The static phase check count goes from 97 to 91, including retry paths.

The regular opening function goes from 4096 to 4080 instructions including padding on CUDA 13.4. The register count increases from 167 to 168 with zero stack. On CUDA 12.8 the listing goes from 4488 to 4464 instructions and keeps 168 registers and a 32 byte frame. The other 78 functions match my control. I reversed the preprocessed edits and checked the host vectors, matrix and activation addresses, prefetch coverage and cluster handoffs. I have no local H100 timing.

I kept the additional phase observation from PR 2870 in the elected lane of warp zero in the closing kernel. Every worker retains the same fixed wait of 26.5 seconds before CUDA initialization.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1443](https://github.com/Layr-Labs/tpow.fast/pull/1443) | LotorSec | 1309.151 | 1309.324 | 1413.65 | 366.21 | 0.4549 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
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
| [3161](https://github.com/Layr-Labs/tpow.fast/pull/3161) | 0x471 | 1323.226 | 1322.185 | 1423.58 | 362.78 | 0.3246 |
| [3174](https://github.com/Layr-Labs/tpow.fast/pull/3174) | 0x471 | 1310.118 | 1309.932 | 1432.30 | 365.48 | 0.2619 |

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
