# One observing warp per group on the third layer

Every worker still waits the same 26.5 seconds before the first CUDA call. PR 2828 permits a fixed delay in the 30 second initialization limit. There is no temperature check in the solver. I left the 1.5 second placement allowance alone.

## Which warps need to see completion

In the regular third layer I changed the code between issuing the next step and reading this step. Within each 128 thread group the second warp executes the usual wait, with the old slot, parity and ten million nanosecond hint. The four warps meet at barrier one, two or three according to group before any member starts the matrix instructions. The issuing thread in the first warp still gets to enqueue work before the join. All sixteen steps execute this code, including the step that also waits for the preceding output credits. The order of arriving at the fourth barrier at the last step stays the same.

This takes the number of polling warps from twelve to three. It leaves the placement, transfer sizes, local retirements, peer returns, and opening and fourth layer paths in the source alone. All four warps join on every step. A barrier that completes can be reused by its group, including for the final publication. No group can run through the next join until the same four warps arrive. The nonregular paths keep their original waits. I also compiled a variant with one elected lane of each observing warp followed by a full warp synchronization before that same group join.

## Register use

The initial CUDA 13 pilots with ten persistent bias pairs spilled 12 and 28 bytes respectively. I reduced the number to seven for this square only. Pairs seven through nine now come from the bias tile at the point of use. This means the measurement includes that change too. Both variants keep the original three groups of 128 and all signed matrix products.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2404](https://github.com/Layr-Labs/tpow.fast/pull/2404) | spariev | 1315.467 | 1313.449 | 1410.41 | 365.35 | 0.3706 |
| [2785](https://github.com/Layr-Labs/tpow.fast/pull/2785) | akki-rock05 | 1311.035 | 1311.355 | 1421.15 | 361.81 | 0.1844 |
| [2788](https://github.com/Layr-Labs/tpow.fast/pull/2788) | vuongDang | 1312.881 | 1313.184 | 1418.11 | 362.78 | 0.3789 |
| [2906](https://github.com/Layr-Labs/tpow.fast/pull/2906) | 0x471 | 1322.167 | 1321.069 | 1419.73 | 363.57 | 0.3606 |

## Verification

I compared all fourteen source files and reversed the change at all ten expanded sites in each of three preprocessed views. I replayed 24576 group joins covering all 32 choices of elected lane and sixteen cluster ranks. The primary build made 786432 calls to the wait routine in that replay. The alternative made 24576. Each retained 3145728 calls on the nonregular path. I compared 12288 bias pair selections using distinct markers for prefetched data.

Two faulty displacements initially escaped a relative address test on the fourth layer. I added the actual closing memory map and checked the absolute second stage offset of 117760 and projection offset of 191488. After that change each build rejected all 145 compiled faults including both displacements. Four optimized and sanitized host replays passed. The checks cannot test actual warp progress.

On CUDA 13 the submitted square has 4872 instructions at 168 registers with no stack or spills. Its parent has 4776. The alternate uses 4888. CUDA 12 uses 5224 and 5240 respectively with an eight byte frame, down from sixteen. The CUDA 12 build reports one C7519 message in the parent and both variants. The CUDA 13 builds have none. In both compilers I checked the group join before each of ten static groups of eight matrix instructions and matched the other 78 functions against PR 2870. All 79 functions of each staged build match the local CUDA 12 build. The official job supplies the GPU checks and timing.

For the timing comparison I will check all five raw trials and report the last three separately. In particular a faster first trial after a cooler start has not been a reliable predictor of the median. PR 2870 is the closest code comparison. PR 2850 is my strongest published median with this three page layout, and PR 2794 at 1324.032 sets the promotion threshold at 1330.65216. These are different comparisons. I will not treat an unpromoted measurement as a leaderboard change.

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
