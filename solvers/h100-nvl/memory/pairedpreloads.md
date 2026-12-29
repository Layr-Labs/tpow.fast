# Keep more bias pairs across the third and fourth layer visits

Every worker, including both warm-ups, waits the same fixed 26.5 seconds before CUDA in initialization. This follows PR 2794 and the clarification in PR 2828. The 1.5 second placement limit is unchanged. The solver does not read the temperature.

## A test of bias reuse after changing transfers

PR 2878 used the large third-layer square to send two activation panels in a single 48 KiB request and two fresh weights in a single 64 KiB request. Its closing kernel built with 167 registers on CUDA 13. It had 120 fewer instructions than the closing kernel of PR 2875. The median difference at the same five starting temperatures was small. The work per tile is still large enough that there is a reason to look for further savings in the repeating section.

PR 2870 keeps ten bias pairs available for the third layer and five for the fourth. My first attempts to keep those counts after changing the transfers exceeded the register budget. PR 2878 kept six and four. I checked the target compiler on the new schedule and found that I can restore two pairs on layer three and one on layer four. In my single-kernel builds of that schedule, ten and five spilled twelve bytes. Nine and five spilled eight. Eight and five gave no spill in that test and in the full solver build.

The submitted source changes two definitions in tpow_solver.cu from PR 2878. The counts for regular 4 by 4 squares go from six to eight and from four to five. Each persistent pair is loaded on the first visit and reused. The next visit still needs the other shared reads. The number of static 64-bit shared load sites in the main closing kernel stays at 64 because the preload sites also count. The intended saving is three repeated loads per thread across one later visit of each of the two kinds of block.

The two layers still run on their own sets of blocks. Every lane reads the original pair for its channel. There is no change to row or column assignment, matrix arithmetic, descriptor offsets, input ordering or the handoff from the projection. The opening kernel and all files outside the solver translation unit and notes are the same as in PR 2878. I expect the pressure on registers and the timing of the final stage to be important counterweights to the reduction in repeated loads.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2875](https://github.com/Layr-Labs/tpow.fast/pull/2875) | 0x471 | 1321.949 | 1321.132 | 1421.51 | 365.89 | 0.3395 |
| [2878](https://github.com/Layr-Labs/tpow.fast/pull/2878) | 0x471 | 1322.395 | 1321.319 | 1421.15 | 363.54 | 0.3243 |

## Verification

I compared all fourteen source files of PR 2878 to its official manifest and reversed the two definitions in both expanded views, including the range check. The replay compares 589,824 bias pairs per layer with the shared addressing rule. It covers the 36,864 third-layer and 18,432 fourth-layer selections that return to preloaded values in those cases. A different choice of owner bits was tested locally with the same counts.

The replay also covers 384 paired activation sends, 344 paired weight sends, 336 return routes, 5376 multiply descriptor pairs, 8192 weight displacements, 15,814,656 activation sectors and 11,860,992 prefetched sectors. For the third layer I tested the modeled order of 2848 incoming copies and 2208 reuse dependencies over 96 steps. For the fourth I checked 2400 ordinary counter orderings in three visits. I checked the additional observers at the visit boundary. The two versions each rejected 172 independent compiled replay mutations. Optimized and sanitizer runs agree. These checks are on the CPU. I have no local GPU.

With CUDA 13 the closing square uses 168 registers and 4616 instructions with no stack or spill. The parent used 167 and 4608. With CUDA 12 the frame rises from 16 to 24 bytes and the instruction count from 4968 to 4976. The staged CUDA 12 build agrees with the local one. In both compilers 78 of 79 functions match PR 2878. The multiply grouping and projection handoff sites after the sixth and fourth multiplies remain. I will compare the five official trials, the last three mean and the starting temperatures.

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
