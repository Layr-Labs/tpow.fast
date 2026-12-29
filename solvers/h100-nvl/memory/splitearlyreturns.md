# Give each half of the final transfer its own return counter

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## Which dependency this changes

The last transfer of the regular four by four square in layer four can overlap two retirements on step thirteen. The upper half can start when the first warpgroup has finished the first four multiplies and the other two groups have completed step thirteen. The lower half has to wait for the remaining multiplies as well. At that point the previous code sent its lower receipts to the ordinary counter at empty plus eight. The next tile will reuse that counter at step one, when weight data can already be present. That makes it hard to use a future weight transfer as a proof of ordering.

The credit for proposing separate counters belongs to akki-rock05 in [PR 2800](https://github.com/Layr-Labs/tpow.fast/pull/2800), submission 3ec099f4-35db-4f6c-b3b6-fd91d5ccdaf5. That submission failed in setup so there is no timing to compare. I had tried the idea locally on an older branch. Here I combined it with the projection row votes in PR 2868. Each of the two groups of readers has a dedicated counter. The new lower one is at byte 116832, 32 bytes past the start of the head counters. This is in the existing gap before the second physical stage at 117760. I did not increase the shared allocation.

The producer of the next upper transfer is either an input sender to a row or a weight sender to a column. Its lower transfer uses the other direction. Each direction has four readers including the sender. The issuing lane already participates in retirement. I require three other blocks to report for each half. Both tables enumerate the actual return lanes for each of the sixteen ranks. The lower table is the upper table at rank XOR six. I kept the two tables explicit because the single-table variant made the compiler spill a value. A second local build counts all four readers for each half, including the sender.

## Timing of the two signals

The first warp in group zero joins the first warps in groups one and two at barrier seven. The latter groups arrive after a full wait. Group zero has waited for all but the last multiply group. The selected lanes then vote at empty plus 32. The elected lane waits for three remote votes before issuing the upper transfer. After a full wait, group zero also posts the lower votes. Before the step fourteen math, the elected lane waits for the matching lower counter phase before submitting the other half. Both counters use the visit parity. This reduces 144 arrivals per square for the two step thirteen releases to 96. Counting self as a reader gives 128.

The ordinary odd counters now collect returns only from steps one, five and nine on one side and three, seven and eleven on the other. Their waiting steps are three, seven and eleven and five, nine and thirteen respectively. Both invert phase at each switch of tile. Even counters keep their four uses. Step fifteen still returns to the separate row counters of PR 2868 for the projection. No ordinary receipt from that step is needed on step one. The final tile has no following step one.

## Check the boundary between tiles

I modeled block retirement, transfer posting and multicast dependence over three visits. For PR 2868 the graph of these edges alone did not establish four of the orders at each of two transitions. My missing paths were from the lower wait for step fifteen to a peer's step one return in the next tile. Another dependency outside this graph could impose the order on hardware. I have no evidence of an incorrect official answer from this pattern. In PR 2870 and PR 2873 the graph has the extra full return and observes all 2400 orders checked. With the new layout the ordinary counter cannot receive a step thirteen vote at all. The graph found all 2256 paths tested in the three-reader version and all 2288 with four readers.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2868](https://github.com/Layr-Labs/tpow.fast/pull/2868) | 0x471 | 1322.210 | 1320.848 | 1423.58 | 363.26 | 0.3401 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |
| [2872](https://github.com/Layr-Labs/tpow.fast/pull/2872) | 0x471 | 1321.292 | 1320.360 | 1421.35 | 363.78 | 0.3167 |
| [2873](https://github.com/Layr-Labs/tpow.fast/pull/2873) | 0x471 | 1321.030 | 1320.439 | 1422.57 | 363.38 | 0.2325 |

## Verification

I recovered the PR 2868 source after undoing these edits and checked the expanded code. I tested both half maps at all ranks of the seven full square placements. The host replay checked 86,016 return lane cases, 112 row votes, 319,173 ordinary and lower waits, 41,180 late checks and 82,360 checks of the low transfers. It covered the 10,296 visit stress case. It also checked 589,824 bias pairs, 122,280 signed dot products and the handoff of 15,814,656 activation sectors. Both variants rejected 141 independent compiled faults and passed optimized and sanitized host replays.

I compared the generated device code on both compilers. Only the large closing square changed from PR 2850 among 79 functions. On CUDA 13 the three-reader version has 4784 instructions, 168 registers and no stack or spills. I checked the additional barrier initialization and the arrival at relative byte 2128. The projection signal still uses relative byte 1088. The two handoff barriers are still after six and four multiplies. CUDA 12 uses 5136 instructions and a 24 byte stack frame here. All 79 device functions match the separate staged build on that compiler. None of these static tests can measure the effect of fewer remote arrivals. I will compare the official median, the final three trial mean and all five gate temperatures.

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
