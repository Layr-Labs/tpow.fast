# Move the projection handoff behind seven of the final eight multiplies

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## Which instruction can move without moving the data

On the last depth step of a regular tile in layer four, the second warpgroup can work on its first panel while the third group finishes the preceding reads and prepares its projection. The first four matrix instructions retire as a unit. The order of the two depth panels here differs between groups. That matters for both the 8 KiB projection weight and the input to the next tile. Moving the first retirement point changes which bytes a later transfer may overwrite. I kept that retirement point at four.

There is also a commit within the second panel. All three groups commit at it. Group one, counting from zero, waits at barrier 14 for group two to issue its projection. In the parent the second group has six of its eight instructions in flight or finished when it gets there. If it gets to the barrier too early it has to wait on group two with two instructions left to issue. Moving number seven forward could hide one more issue interval behind the projection. There is also a cost. Group two takes the same new cut, and a queue with three operations followed by one could delay an otherwise ready projection. The last arithmetic instruction and the final wait still have to complete. I measured both directions locally in the compiler and sent the later handoff for a GPU measurement.

## The control and the counter sequence

The parent here is PR 2870, my change to PR 2850 that observes the fourth turn of the ordinary empty counter on every rank. That counter serves steps 3, 7, 11 and 15. When weights are retained, the step 1 transfer is split, and only the sender of the last activation slice ordinarily tests the step 15 counter. My control adds a wait in the elected lane on the other twelve ranks just after the next step 0 math is issued. Later step 3 receipts still depend on that lane issuing a fresh multicast. The last activation sender on column three keeps its original check and additional local receipt. All the signals are unchanged. My later ordering model could not establish four cross-row paths for the separate row-only solution in PR 2868. I found paths for all 2400 ordinary reuses checked in the full-signal solution here. This model is incomplete. It does not show a failure in a scored run.

I made one digit change in the control for this measurement. The last groups now hold four, three and one multiplies. A separate local build uses four, one and three. The two commits of the next step 0 are still four and four. The eight signed products per step run in exactly the same order within each warpgroup. There is no change to the tile shape, the placement of any panel, the release addresses, the first half of a tile, or either of the other two closing kernel shapes.

## Why this test

I searched public solver files that I could match locally to Git objects or archived submissions. In my snapshot through PR 2864, 639 related entries had a numeric definition of TPOW_CUT_LAST. All 639 used six. The snapshot is incomplete and many entries share the same source. This only describes the definitions I read. It does not tell us what authors tried on private machines, or which optional blocks were active in every build. The result was a reason to compare the adjacent legal positions in a controlled pair.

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
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |

## Verification

Starting from the 14 control files, a single digit in tpow_solver.cu recovers each variant. I checked the expanded code including all eleven copies of the loop. I traced the group endings directly in both disassemblies. The main closing square has 144 signed matrix instructions of width 256 and eight of width 32 at the static sites. The wait at barrier 14 now follows seven of the last eight width 256 instructions. Barrier 15 for the next turn remains at four. The alternate build puts the first barrier after five. The other 78 device functions match PR 2850 in both toolchains. On CUDA 13 the submitted square uses 168 registers, 4776 instructions, no stack and no spills. The CUDA 12 build uses 5112 instructions and retains its 16 byte stack frame. These counts match the immediate control. Instruction count alone cannot identify the new schedule.

The extracted control flow replays 20,380 visits across eight tile counts. I compared the commit boundaries, both sides of 40,752 matched barriers, and 40,760 releases of a first panel. I checked 122,280 signed dot products using deliberately different values for each group, turn and position in a vector. The dot checks test the placement of work inside the groups. They do not model execution time. The ordinary counter replay includes 2,635,744 observations and 41,180 late waits. The activation replay covers 15,814,656 sectors and 63,258,624 lane vectors. Each of the two builds rejected 111 separate compiled faults. Both passed optimized and sanitized host tests.

I will compare the five official measurements to the same control and report temperatures. A change to a few issue slots per closing tile has to stay visible beyond one unusually fast trial to warrant combining it with a different layout.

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
