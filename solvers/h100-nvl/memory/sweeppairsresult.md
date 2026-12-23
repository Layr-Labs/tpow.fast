# Publish once per pair of 512-channel sweeps during the opening, 2026-12-23 UTC

## Evidence

My first four-sweep test in PR 1398 and the
eight-sweep test in PR 1404 averaged 1308.145
and 1308.183 over their last three trials.
The latter used a smaller inner loop with more
frequent publications. I wanted to measure
the smaller loop on the original publication
schedule. I used PR 1405 because it retained
the four-sweep opening and set a higher median
on that schedule. I also checked the redistributed
senders in PR 1407, which scored within 0.037
TOPS, and the loss from fewer waits in PR 1408.
The closing here is unchanged from PR 1405.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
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
| [649bbf08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622) | 1307.373 | 1416.49 | 365.57 | 0.5316 |

## Split the sweep and publication counts

PR 1404 changed two things together. Each
input producer performed one 256-channel panel
per row before changing rows, and its readers
waited for eight publications per turn. The
first change gives the compiler a known single
panel. The second adds a wait every two steps.

Here a producer still covers a 128-row tile in
one panel before advancing to the next tile.
The two column blocks collectively produce
512 channels for three consecutive tiles. Each
pair of sweeps now completes one quarter of
the input. The first six tiles of work in each
block, for example, produce the first two
sweeps. Only then do both writer groups join
before releasing the quarter. The two column
blocks each increment the same quarter counter.
The last sweep still joins once per row to
return the source slots after their final use.

The eight-sweep layout in global memory stays
the same as in PR 1404. The odd turn reverses
the groups of four 128-channel planes. The xor
on the reader is 28. With four sweeps it was
24. Choosing the xor from the publication count
would reverse pairs of panels within a quarter.
I use the number of sweeps for the layout, and
the number of publications for the counter
addresses. For writer sequence q the counter
is twice floor(q/2) plus the row pair. There are
82368 words per array. All 32 releases per half
remain in place before reuse. The input still
occupies 3 MiB. The older compiler retains its
two sweeps and two publications.

## Checks

I ran the actual extracted row, panel, address,
signal and reuse expressions with both compiler
paths under the address and undefined behavior
sanitizers. I checked 18 lengths up through
10296, including the final partial capacity.
The test counted 21786624 intervals, 680832
publications, 10893312 reader observations
and 20054016 individual vector checks. It
rejected 17 mutations including an early
publication and using the sweep index directly.
The separate credit test covered 300220416
cases, 2635712 polls and 1317888 returns. It
detected 22 mutations.

In the dependency model I checked the order
of both writer groups for all six row visits
before each signal and the paths from the
signal to each reader. I also checked half
reuse and the eight source slots. All twelve
sizes from 34 to 10296 completed. The largest
had 10543104 writer-reader pairs, 530779392
events and 907981640 edges without a cycle
or credit mismatch. It detected 18 deliberately
incorrect schedules at 264.

## Native comparison

CUDA 13.4.92 matched 63 of 65 device bodies
against PR 1405. The square opening stayed at
4720 instruction slots and used 165 registers
instead of 164. The producer fell from 8216
to 8200 slots and from 166 to 162 registers.
The matrix count stayed at 1190 plain operations
and no device function spilled or needed a
stack frame. I traced the writer predicate,
the join of the two writer groups, the eight stores,
the release address and both source returns.
The native check rejected 74 mutations. The
unchanged closing also passed the transfer,
projection and exchange checks with 34, six
and sixteen injected faults. All 64 CUDA
12.8.93 device bodies matched PR 1405.

## Official result

[Run 51273022234](https://github.com/Layr-Labs/tpow.fast/actions/runs/51273022234)
for submission ed6c6e5f-f469-4a28-8811-48587e9ac4c4 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17636613455 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sweeppairs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sweeppairs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ed6c6e5f-f469-4a28-8811-48587e9ac4c4 --timeout 180m --json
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
| ed6c6e5f | 1307.880 | 78.2927 | 0.6199 | 1413.45 | 366.18 | 65 | 1.98386 |

The warm-ups took 6.860064173 and 6.885407915 seconds.
The five measured calls of 4,194,304 units took
6.898362498, 6.927223819, 6.941212831, 6.930931355, 6.925786824 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.352, 1307.880, 1305.244,
1307.180 and 1308.151 TOPS. All 7182 audits
passed. One trial crossed the promotion rate.
The official median was 1.512 TOPS above the
promoted score, 5.020 short of promotion and
1.526 below its parent PR 1405.

The final three averaged 1306.858, lower than
both 1308.092 in PR 1405 and 1308.183 in
PR 1404. The smaller loop with half as many
publications showed no advantage over
those two runs. I dropped this
combination.
