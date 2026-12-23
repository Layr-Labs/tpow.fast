# Use the last two layer four handoffs to carry both packet completions

## Evidence

PR 1407 changed which ranks deliver the final
packet. The median rose just 0.037 TOPS from PR
1405, and the final three averaged 1308.084
against 1308.092. I kept its equal sender
load and checked which of the repeated waits
could be removed without changing any handoff.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |

## Reason for the change

The square closing had three paths waiting on
the same two packets. In this schedule group
two is already the first to do the last eight
matrix operations. It cannot reach its existing
handoff to group zero before it has seen both
transactions finish.

Only on the CUDA 13 square path, I now let group
two acquire the early packet and issue its four
upper matrix operations. It waits on the ordinary
stage before the four lower operations. The
group then arrives at barrier nine. Group zero
joins that barrier before step fourteen, commits
its step fourteen operations and arrives at four.
Group one joins four before its first step
fifteen matrix instruction. The elected issuer
in group zero has joined nine too. This removes
the second pair of waits from the end of its step
fourteen. The supplemental credit there applies
only when the row count is one. That path keeps
the old code.

The [PTX memory consistency relations](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#memory-consistency-model-relations)
give synchronization between an arrival and
a sync at the same CTA barrier. The program
order and these two synchronization edges give
a transitive order from each successful acquire
to the corresponding consumers. The [bulk copy
completion rules](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-cp-async-bulk)
cover the async proxy fence at completion.
The same shared destinations are used. Both
transaction barriers still get an observer.
There is no change in arrival counts, credit
generation, upper retirement, use of barrier
ten for projection or release of storage.
Moving nine ahead of the second acquire would
break this argument.

## Checks

I ran the two transfer models again under the
address and undefined behavior sanitizers.
The extracted code matches the prior version.
Each compiler path covered 639168 stages,
1278336 requests, 5113344 individual deliveries
and 73304899584 bytes. The two paths caught
30 and 14 injected errors.

The closing dependency model now removes the
direct waits from groups zero and one and the
issuer. It checks every edge on the paths from
both completion events to group zero at step
fourteen, to its step fifteen operations via
barrier ten and to group one via four. I added
six reversed dependencies targeting these paths.
It rejected all 43 injected faults at size 264.
All twelve positive sizes from 34 through 10296
completed. At capacity that includes 9987 regular
visits, 511499136 events, 907796602 edges and
1118336 ownership checks, without a cycle or
mismatched credit.

CUDA 13.4.92 matched 64 of 65 device bodies.
The routed square closing fell from 4040 to
4008 instruction slots, still 167 registers.
There is no frame or spill. I checked the
warp group index and branch targets, the
two remaining waits and both retry loops,
the eight matrix operations before the
signal on four, and the two groups of four
around the final wait before the arrival
at nine. The checks caught 77 changes in the
native instructions. The earlier projection
and exchange checks caught six and sixteen.
All 64 CUDA 12.8.93 bodies matched PR 1407.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
