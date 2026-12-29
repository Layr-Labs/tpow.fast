# Move the other projection handoff one multiply into the next panel

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## The two dependencies at a closing boundary

At the end of one regular tile the third warpgroup issues its small projection. The second warpgroup can then complete its large product and launch its own projection. The third group has a separate dependency while getting started on the next tile. In this experiment I changed where it observes that second dependency.

My PR 2870 control already has one additional phase check for the ordinary counter at offset 24. That is a wait on the completion of a previous set of arrivals. It is separate from the two 256-thread barriers between warpgroups. I kept the extra check in place throughout both experiments. On the other twelve ranks outside column three it runs inside the existing elected lane. The original wait on column three is in the sender of the last activation slice.

Barrier 14 stands between the third group's projection and the rest of the second group's last large dot product. My previous test moved this one from six to seven out of eight. This time I restored six. Barrier 15 stands between the second group's projection and the rest of the third group's first product on the next visit. That is where I now vary the number of large instructions before the wait.

## Change one digit relative to the control

The regular opening step of layer four batches two depth panels, each a sequence of four signed matrix multiplies. The first commit at step zero in the control occurs exactly at the panel boundary. Group two, counting from zero, checks barrier 15 there on a continuing visit. The other warpgroups commit at the same cut without joining that particular wait. I changed the cut from four to five. That lets the first multiply of the other panel issue before the dependency. It also leaves three operations between that wait and the next commit. The control in the other direction cuts at three. Either way a commit moves across a panel boundary and the issue order within the tile stays fixed.

A later cut can give the preceding projection one more issue interval to finish. It may also occupy the matrix pipeline at a time when the projection itself needs to issue. An equal number of commit instructions does not answer which effect matters. I am testing one position at a time to keep the result interpretable.

## What stays in place

There is no step zero barrier 15 wait at the start of the first tile. There is no matching signal for that barrier at the end of the last one. Step 15 keeps three groups of four, two and two operations, with the retirement point for its first panel at four. That retirement point controls what can be overwritten by the 8 KiB projection weight and the next activation slices.

I kept the memory plan of PR 2850 with the full return map of PR 2870. The return model checks paths through the column three signal, the step 14 receipts and the step 1 split at the transition. It can establish the 2400 dependencies tested for the two cuts here. I have held the earlier row-only scheme from PR 2868 out of these experiments because the same model could not establish four of its cross-row paths per visit. That finding concerns this model's coverage. None of the scores from these three parents had a reported wrong output.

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
| [2871](https://github.com/Layr-Labs/tpow.fast/pull/2871) | 0x471 | 1321.753 | 1320.750 | 1423.58 | 363.13 | 0.3587 |

## Verification

Removing the one changed digit in the source restores PR 2870. I checked the expanded code including all eleven copies of the loop. I traced group boundaries in the emitted instructions using both CUDA 12 and CUDA 13. At the static site for step zero there are eight signed matrix instructions of width 256. The submitted version commits at five and eight. The other version commits at three and eight. The 256-thread wait for barrier 15 follows five or three as appropriate, while the wait for barrier 14 stays after six of the last eight. The complete square has 144 signed width 256 and eight width 32 matrix instructions. Only that square differs from PR 2850 among 79 device functions. On CUDA 13 both versions have 4776 instructions, use 168 registers and have no stack or spill traffic. With CUDA 12 the submitted version has 5112 instructions and retains a 16 byte frame. The instruction counts and register counts of the submitted square are the same as in PR 2870.

I replayed 20,380 visits across eight counts, including the case of just one tile. For each of the 40,752 matched barriers I checked that both groups participate when required. For the 40,760 releases of a first panel I checked the exact panel and count of completed operations. Across 122,280 signed dot products I compared the result of the ordered work to a separate sum on the same inputs. Other tests included 2,635,744 ordinary observations, 41,180 late waits, 15,814,656 activation sectors and 63,258,624 lane vectors. Each version rejected 111 independently compiled faults and passed its optimized and sanitized host replays. The replays do not model GPU timing or guarantee every possible thread schedule.

I will compare the five official trials and the final three rates with PR 2870 and the change to barrier 14. The temperatures at the start of the trials differ between runs so this will not establish a causal timing effect on its own.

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
