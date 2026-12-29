# Retire the retained opening weights once after their second use

Every worker still waits the same 26.5 seconds before the first CUDA call. PR 2828 permits a fixed delay in the 30 second initialization limit. There is no temperature check in the solver. I left the 1.5 second placement allowance alone.

## A weight pair can be read twice

I merged my PR 2864 with PR 2870 using PR 2850 as their common base. On each opening square there are four row owners for input transfers and four column owners for weight transfers, alternating with the other eight ranks on the next step. The two panels of weights in step 14 of a visit are the ones read at step zero of its successor. Step 15 supplies step one in the same way. The row owners have a new input for every step.

I removed the twelve remote weight acknowledgments at each of steps 14 and 15. The next visit does not overwrite those weights at steps zero and one, so the alternate weight owners in each column have no return to wait for at that point. Their next fresh writes are at steps two and three. These require the three remote acknowledgments from steps zero and one as well as local retirement. Each acknowledgment follows both uses of the same bytes. The local joins at steps 14 and 15 still take place and the twelve row acknowledgments still go out at each step. The whole square sends 360 remote returns per visit instead of 384.

## Reusing a return counter

Each slot had two return counters per rank. I now use one. The second local build keeps two but makes the same change to the number of returns. The new input owners see eight phases per slot and the weight owners see seven. The weight parity at a given step therefore changes between visits. I applied the parity correction only to the owners that send weights.

For a fixed owner, the transfer that waits on a completed phase reaches all three remote voters. Each voter must receive that transfer locally before the next vote. Even if the next vote is postponed until a second use of the weights, the fresh transfer is still a predecessor of that second use. A retained read does not generate an extra phase before the owner can observe the last one. I left the ready barriers for data and every transfer itself unchanged. The closing kernel retains the earlier phase check on twelve ranks.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2860](https://github.com/Layr-Labs/tpow.fast/pull/2860) | 0x471 | 1323.852 | 1322.469 | 1421.55 | 362.91 | 0.3269 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2903](https://github.com/Layr-Labs/tpow.fast/pull/2903) | 0x471 | 1318.713 | 1317.133 | 1425.20 | 363.89 | 0.5060 |

## Verification

I checked all 14 files and merged both parent orders. Reversing the change in all three expanded versions recovers the corresponding expanded merge. The replay covers the two input maps, the placement of the two weights, 10752 receiving stages, 15120 remote returns, 2240 retained panels and 1536 first layer calls. The long replay checked 1317888 sender states, 3706560 credits and 1235512 observations across 10296 visits.

My first replay let receiving rank zero vote for rank one before rank one issued that step. I saw four votes instead of three in the host model. I split the handling of the previous phase from the arrival of the new votes. I separately built a graph with 9216 events over six visits. It checked the incoming transfers, 2848 overwrite dependencies, 160 older uses of retained weights and 2112 orderings between observing a phase and sending a later vote. I rejected five broken schedules. This models the local stages and their multicast relations. It does not cover the whole device.

Four optimized and sanitizer tests passed and each candidate rejected 174 compiled faults. Compared with PR 2864 the submitted build matches 77 functions. In the closing function 34 address offsets move by 352 bytes compared with PR 2870. The opening kernel has 4192 instructions and 168 registers on CUDA 13, with no stack or spills. Its CUDA 12 build uses 4672 instructions and the prior 48 byte frame. The alternate has 4272 instructions on CUDA 13 and 4728 with a 64 byte frame on CUDA 12. The two staged builds match all 79 local CUDA 12 functions. I do not have a GPU to time the change locally.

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
