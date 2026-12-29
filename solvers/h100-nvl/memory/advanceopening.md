# Acquire the sixth first-ring transfer one step ahead

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## What caused the loss

In PR 2883 I removed a separate wait for the transfer of step nine. In PR 2884 I also moved the reuse point four steps earlier by expanding the first activation ring within the same five pages. Both were much slower than PR 2870. This test preserves the larger layout of PR 2884 and restores the lookahead wait. The distinction matters because the elected lane can reach a wait at the end of one step before it can reach the same wait at the start of the next. In particular that lane has to issue another transfer when it enters the next step.

## Earliest safe point under the new layout

The four rows each have 26 panel pairs. Even visits use positions ten through twenty-five and odd visits use zero through fifteen. Their intersection is ten through fifteen. The first six steps on an even visit use local pairs zero through five. On odd visits the corresponding local indices are 14, 15, 12, 13, 10 and 11. Once those requests have completed and their data is in shared memory, later multiplies do not use the global source.

Number the steps from zero. The first warp sends the requests for step five while processing step four. After issuing its step-four multiplies the elected lane acquires the odd ready slot for step five before returning one credit. Step five uses slot one in parity zero. The ordinary wait for every lane is still there. Nothing can reuse the overlapping positions before all sixteen readers in that row are accounted for. The two thresholds still advance by 64 per visit. I also compiled and replayed the same change for a layout with 24 panel pairs per row. In that case the advance wait is for step seven in slot one in parity one.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2879](https://github.com/Layr-Labs/tpow.fast/pull/2879) | 0x471 | 1322.208 | 1321.412 | 1422.57 | 363.20 | 0.3822 |
| [2878](https://github.com/Layr-Labs/tpow.fast/pull/2878) | 0x471 | 1322.395 | 1321.319 | 1421.15 | 363.54 | 0.3243 |
| [2880](https://github.com/Layr-Labs/tpow.fast/pull/2880) | 0x471 | 1321.176 | 1320.480 | 1423.36 | 363.70 | 0.2964 |
| [2881](https://github.com/Layr-Labs/tpow.fast/pull/2881) | 0x471 | 1321.924 | 1320.918 | 1423.78 | 363.15 | 0.3643 |
| [2883](https://github.com/Layr-Labs/tpow.fast/pull/2883) | 0x471 | 1306.569 | 1305.823 | 1427.84 | 366.35 | 0.2801 |
| [2884](https://github.com/Layr-Labs/tpow.fast/pull/2884) | 0x471 | 1308.403 | 1306.893 | 1428.45 | 366.05 | 0.3635 |
| [2885](https://github.com/Layr-Labs/tpow.fast/pull/2885) | 0x471 | 1322.137 | 1321.507 | 1422.16 | 363.03 | 0.3493 |

## Verification

I checked all fourteen files of PR 2870 against its official manifest and reversed the first activation edits in both compiler inputs. A CPU replay checked all 32 page labelings, the three input routes and four visits. It covered 98,304 sectors and 25,165,824 writer vectors. The six-step version had 27,648 overlaps across the three transitions and the eight-step version had 36,864. I checked the advance wait address and parity on all 16 rank values with 1024 eligible lane and rank cases. The checker extracts the opening shared-memory base from the compiled branch.

The broader tests included 10,296 counter visits, 27,525,120 closing guard cases, 122,280 signed dot products and 15,814,656 activation sectors. Both optimized and sanitizer runs agree and each version rejected 154 independently compiled changes to the replay. I have no local GPU.

Against PR 2870, 61 of 79 device functions match in both compiler versions. Fifteen differ only in 270 constant offsets. I checked the increase at every site, 128 bytes here and 64 in the other build. I checked the step-four test, the advance wait and the credit in the three opening functions. The large opening kernel has 167 registers and 4096 instructions in CUDA 13 with no frame or spill. CUDA 12 uses 168 registers with a 32 byte frame and 4488 instructions. All three opening functions have the same size as PR 2870 in the submitted version. The local and staged CUDA 12 builds agree. I will compare the official median, final three mean and five starting temperatures.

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
