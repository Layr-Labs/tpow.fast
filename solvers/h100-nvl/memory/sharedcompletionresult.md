# Use the last two layer four handoffs to carry both packet completions, 2026-12-23 UTC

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

## Official result

[Run 51271957622](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622)
for submission 649bbf08-644b-45a8-953a-c4faf0ddd6d9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17636761815 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sharedcompletion.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sharedcompletion.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 649bbf08-644b-45a8-953a-c4faf0ddd6d9 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| f39f874c | 1303.254 | 78.0158 | 0.5549 | 1412.43 | 367.02 | 65 | 1.95560 |
| 36f3bc11 | 1304.268 | 78.0765 | 0.4775 | 1419.12 | 366.75 | 65 | 1.96830 |
| 6dfa9dc2 | 1302.843 | 77.9912 | 0.9200 | 1411.82 | 367.28 | 64 | 1.96780 |
| 6e9f2f4a | 1303.817 | 78.0495 | 0.6989 | 1417.09 | 367.42 | 65 | 1.97092 |
| 53523dd4 | 1303.127 | 78.0082 | 0.4804 | 1413.65 | 366.95 | 65 | 1.97166 |
| 59b25e5d | 1302.359 | 77.9623 | 0.4425 | 1410.81 | 367.22 | 65 | 1.97611 |
| 4c0b78fc | 1303.546 | 78.0333 | 0.3760 | 1413.65 | 366.59 | 65 | 1.97115 |
| ebe62aac | 1196.962 | 71.6529 | 0.3755 | 1405.79 | 361.19 | 66 | 1.98437 |
| a7c18688 | 1159.253 | 69.3956 | 0.1707 | 1529.28 | 369.35 | 66 | 1.97165 |
| b6e80a58 | 1300.429 | 77.8467 | 0.1505 | 1410.81 | 367.77 | 66 | 1.98428 |
| 23c5b96f | 1296.506 | 77.6118 | 0.3543 | 1404.12 | 368.89 | 66 | 1.95492 |
| 14dd1b34 | 1308.476 | 78.3284 | 0.9655 | 1405.74 | 366.65 | 64 | 1.98431 |
| 5ca45c90 | 1308.797 | 78.3476 | 0.3904 | 1420.74 | 365.74 | 65 | 1.98436 |
| b27c052c | 1306.921 | 78.2353 | 0.5910 | 1414.52 | 366.73 | 65 | 1.98434 |
| a26e7ca6 | 1306.751 | 78.2251 | 0.8720 | 1406.76 | 366.87 | 64 | 1.98405 |
| 494f3512 | 1305.693 | 78.1618 | 0.6964 | 1404.45 | 365.85 | 65 | 1.98361 |
| d9db827a | 1308.063 | 78.3037 | 0.2487 | 1415.68 | 365.66 | 66 | 1.98400 |
| 7c786d8a | 1307.170 | 78.2502 | 0.5344 | 1415.88 | 365.89 | 65 | 1.98475 |
| c795a479 | 1308.439 | 78.3262 | 0.4904 | 1413.45 | 365.97 | 65 | 1.98460 |
| c57040ff | 1309.406 | 78.3841 | 0.5222 | 1416.28 | 365.57 | 65 | 1.98547 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 649bbf08 | 1307.373 | 78.2624 | 0.5316 | 1416.49 | 365.57 | 65 | 1.98372 |

The warm-ups took 6.863831104 and 6.889429271 seconds.
The five measured calls of 4,194,304 units took
6.906222624, 6.929910372, 6.943006551, 6.922088308, 6.931178059 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1311.857, 1307.373, 1304.907,
1308.850 and 1307.134 TOPS. All 7182 audits
passed. No measured trial crossed the promotion
rate. The median was 1.005 TOPS above the
promoted score, 5.527 short of promotion
and 2.070 below PR 1407.

The last three averaged 1306.963 against
1308.084 for PR 1407. The smaller device
body still took 10.955 ms more at the median.
I returned to the direct waits on both
packets.
