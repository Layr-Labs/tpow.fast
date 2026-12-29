# Observe the final return on every active rank before the next release

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## What happens at a tile boundary

The notes of PR 2794 mention prior missing waits found with synccheck. I examined the expanded fourth-layer path. I cannot identify the precise sites of that earlier diagnostic or run the same tool locally. I found a specific issue in the source used by PR 2850. The [PTX rule for primary phases](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier) requires a successful observation of the completed phase before an arrival in the following phase of that counter.

The ordinary return counter 24 bytes past the start of the empty array takes steps 3, 7, 11 and 15. The next readers normally test it in steps 5, 9, 13 and 1. After the first tile the kernel handles step 1 in parts. Only the issuer in column three tests the counter for the last release. All sixteen blocks have received that release. In the other twelve blocks the next step 3 can advance the same counter again without a successful observation in between. The old output audits passed. The missing check concerns the synchronization contract.

## Keep the return address and add the twelve missing checks

I preserved the ordinary signal, the separate local signal in column three and the five pairs of bias values kept in registers. Only the prefetched fourth-layer path in tpow_solver.cu has a new condition. On visits with a predecessor the elected lane in the first warp in columns zero through two waits for parity one of the ordinary counter. On column three the existing wait in the last input slice stays in place. The first visit has no predecessor and no extra wait.

The first warp already has an elected lane responsible for issuing step 3. It checks the counter after submitting the matrix instructions for step 0. I checked the return map in both directions. Each block that sends a step 3 receipt to this rank needs an activation or a weight from this rank for step 3. Its three consumer groups release the stage only after consuming that data. The transfer therefore provides an ordering path from the successful wait in this rank to the subsequent receipt at this rank. I checked this for all five destinations from each of the sixteen ranks, including the cases with a local receipt. The wait in column three occurs before the high input slice reaches the receivers at step 1.

The second local version moves the extra wait one step later. Both use the same return addresses and the phase sequence of the parent. The source addition is six lines. I checked that removing them gives the PR 2850 manifest and stripping eleven expansions plus adjusting diagnostic line numbers restores both expanded CUDA 13 branches.

A signal after step 15 from each of the 16 blocks to five owners is more traffic than the last input slice needs. A separate experiment sends signals to column three only and changes the phase calculation at the other steps. Here I wanted to keep all other traffic, registers used for bias, the precision and order of all products and the placement of memory as close to PR 2850 as possible.

I also checked the adjacent counter at offset 8. Its last return is needed to start the lower half of step 15. A sender of that lower weight half orders the consumer blocks in its column directly. A sender of the lower activation half orders its row, including column three. At rows two and three the final return to column three is itself waiting for the entire column. That closes the cross-row path through the last slice at step 1 before an ordinary step 1 receipt can be issued. For a step 1 receipt from rows zero or one directed to rows two or three on that column, step 0 issued by that peer waits for the full column of step 14 returns. The elected lane starts the lower half of step 15 before its block returns step 14. A destination on row zero or one needs just the three row peers. This argument uses the dense return map and the existing step 1 split.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2865](https://github.com/Layr-Labs/tpow.fast/pull/2865) | 0x471 | 1320.031 | 1319.603 | 1421.55 | 363.79 | 0.4068 |
| [2866](https://github.com/Layr-Labs/tpow.fast/pull/2866) | 0x471 | 1322.952 | 1322.245 | 1424.80 | 363.01 | 0.3542 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2862](https://github.com/Layr-Labs/tpow.fast/pull/2862) | 0x471 | 1321.250 | 1320.475 | 1420.74 | 363.17 | 0.3840 |
| [2868](https://github.com/Layr-Labs/tpow.fast/pull/2868) | 0x471 | 1322.210 | 1320.848 | 1423.58 | 363.26 | 0.3401 |

## Verification

The main closing square is the only one of 79 device functions that changed relative to PR 2850. For the submitted version CUDA 13 still uses 168 registers. There are 4776 instructions compared with 4784 in the parent and no stack or spill traffic. The emitted code gains two phase check instructions associated with one new wait loop. CUDA 12 uses 5112 instructions in this square instead of 5128 and keeps its 16 byte stack frame. The addressed final remote and local returns remain in place. The two barriers between the projection and neighboring matrix instructions still follow six of the last eight and four of the next eight multiplies.

I checked 27,525,120 choices of the step, thread, rank, elected lane and visit at the new gate. There were 10,752 positive cases. I checked 560 step 3 dependencies over seven placements of a complete square. I replayed 2,635,744 ordinary observations with 41,180 late waits over a stress case with 10,296 visits. The arithmetic model includes 20,380 turns, 40,752 barrier matches and 122,280 signed dot products. The layout tests include 15,814,656 activation sectors, 10,543,104 requests, 63,258,624 lane vectors and 12 handle maps. Both builds rejected 111 independently compiled mutations. Optimized and sanitized host replays agreed.

The model covers the return protocol and the checks above. It cannot certify GPU synchronization globally. PR 2850 reached 1324.583 and PR 2794 reached 1324.032, with four cooler starts in PR 2850. At this scale I will compare the median and the last three rates and report the five starting temperatures. A difference of a few tenths in one measurement is weak evidence of a speedup.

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
