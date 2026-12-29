# Release the step fourteen gate after six of the last eight multiplies

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## Which group is waiting

On the closing square of PR 2870 the first warpgroup waits on barrier nine just before its eight matrix operations in step fourteen. The third warpgroup sends this signal only after it has issued all eight operations of step fifteen. I move that arrival to the second of the three commits in step fifteen. The first six operations are already issued there. This offers two more issue opportunities to start work on the preceding step.

This signal spaces the warpgroups. The third group has already acquired the shared inputs. The first group waits for its own step to be ready and consumes a different stage. Each group still participates in retiring those inputs. The return for step fourteen still follows the first wait at depth two on group two. The projection still waits for the first four reads of step fifteen, and the signal on barrier ten stays after that wait. Only then can group zero start step fifteen. Barrier four still links the end of the first group's step fourteen to the second group's step fifteen.

The first group could start earlier and finish its stores sooner. It could also take cycles away from the third group and delay the projection. I kept both waits at two in the submitted version. The local comparison uses three at the earlier wait.

## Why this commit

I kept the existing four, two and two groups. That puts the signal next to a real commit and avoids adding an instruction to count positions at runtime. The phase and the operation index are template constants. I added the arrival at the cut next to the second group's wait on barrier fourteen in TPOW_L4_STAGE_INLINE in tpow_solver.cu. I removed the old arrival that followed the entire matrix sequence. Only the main routed fourth layer uses the moved signal. There are 128 participating threads on each side.

The previous two comparisons lead to different expectations. In PR 2871 changing the cut from six to seven made a 0.570 TOPS difference against PR 2870. PR 2892 changed a later wait and gained 1.280. Their last three means rose by 0.315 and 1.753 respectively. The temperatures also changed, so I would not use these differences as independent gains to add together. The test here keeps both the cut at six and the earlier wait at two. If the projection is delayed, I would expect the score to fall even though the gate opens sooner.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [811](https://github.com/Layr-Labs/tpow.fast/pull/811) | 0x471 | 1298.796 | 1298.500 | 1406.96 | 368.30 | 0.2696 |
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [2892](https://github.com/Layr-Labs/tpow.fast/pull/2892) | 0x471 | 1322.463 | 1322.188 | 1423.78 | 363.10 | 0.3159 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |

## Verification

I checked the source against all fourteen files of PR 2870, including both expanded sources and the eleven instances of the scheduling macro. I verified the three commits of four, two and two, and the single arrival from group two at the sixth multiply in the final step. The CPU replay covered 20380 such arrivals, even returns and projection transfers, 40752 barrier matches, 40760 first panel releases, 122280 ordered dots, 27525120 guard cases and 15814656 activation sectors. Optimized and sanitizer tests passed for both variants. Each variant rejected 125 separately compiled faults. I have no local GPU.

I counted the matrix operations preceding each arrival in the device code. Barrier nine moved from 144 to 142. Barriers ten, fourteen and fifteen stayed at 144, 152 and 152. All 78 other functions match PR 2870. Both main kernels have 168 registers. My CUDA 13 build has 4776 instructions without stack or spills. My CUDA 12 build has 5120 instructions and a 16-byte frame. Its local and staged device builds agree. The two alternatives differ by a single bit in the device code. I will compare the median, last three mean and five starting temperatures.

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
