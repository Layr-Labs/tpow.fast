# Process 56 grids per grouped allocation and shift four strips to the regular closing workers, 2026-12-23 UTC

## Comparison

The two 39-grid entries I measured with grouped
activation pages each cleared the next promotion
rate on the first timed trial. Each missed the
rate on four trials. The 1308.885 TOPS median
of PR 1392 was 2.517 above the promoted result
and 4.015 below the next threshold. PR 1393
saved 232 instruction slots in the square closing
kernel and recorded 1307.076. Its spread was
1.0131 percent against 0.8591 percent. The last
three trials averaged 1304.461 against 1306.107.
I used the shorter instruction sequence as the
fixed control to test the number of grids per
batch. It has no demonstrated rate advantage.

Two observations motivate this experiment.
In the measurements published with PR 1380,
0xChqrles reported 11.6 ms outside the kernels
with 39 grids and 7.4 ms with 65 grids on their
NVL. They also found that the cost of the final
bundle depended on how the private timing loop read
its results. Their comparison suggests that reducing
boundaries could help. It does not predict the size
of the effect on the official harness.

My previous 56-grid PR 1317 used 44352 individual
page handles. Initialization alone took more than
nine seconds per trial. Its measured median was
1304.737 and its final three averaged 1303.340.
The grouped setup in PR 1393 took between 0.663
and 0.671 seconds on the five timed trials, using
486 handles. Increasing the number of these larger
handles keeps it below 700. Initialization and
timed work remain separate.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |

## Schedule

Two constants changed. The batch limit is 56 grids.
For this range the original closing split assigned
two extra strips plus one to the regular workers.
I increased the addition to two. The proportion
going to the narrow workers is now 444 / 14784,
or 37 / 1232. It was 309 / 10296. For a full
batch there are 14340 regular visits and 14208
visits on each supplemental worker. They differ
by 132 visits instead of the earlier 99. These
workers have different responsibilities. A full
strip there consists of four rows of eight visits.
For shorter batches the code still rounds down
the supplemental packet count, then assigns
every remaining strip to the regular workers.

Each grid has 12672 units. With 56 grids there
are 709632 units in a full batch. For 4194304 units
before the CPU suffix, that is five full batches
and a remainder of 646144. With 39 grids it was
eight full batches and 240640. The application
can still request any input length. The earlier
producer, the front halves, the deferred result
reader, the ending join and the fallback decisions
all use the actual length.

There are 7392 strip pairs at capacity. The 128 MiB
handle has 64 pages of 2 MiB. Rounding the pair
count to 7424 gives 116 groups of six handles.
The 696 handles own 44544 pages, 87 GiB in total.
Each of the last six handles leaves 32 pages
unused. The allocation has a time and space guard
and retains the dense path on setup failure. I
used a mock allocator to cover 8796 cases including
8673 failure cases. There were 123 complete remaps.
Five sample patterns fell back to dense storage
for insufficient agreement in the probe tests.

## Checking coverage and addresses

I compared the sources with PR 1393 and confirmed
the two one-line differences. I regenerated models
from these sources. The sanitized partition check
covered all 709632 possible positive lengths in a
batch. It reached 14751 distinct online visit counts
and kept the conventional path for 1584 lengths.
The host test exercised 1290813 schedules including
445744 replays. The L1 reader and credit test
checked 410517504 cases. The bias model followed
43990720 visits and 2815406080 words.

The plane check exercised both phases over 22708224
positions. It compared 5813305344 factored vector
stores and checked the input boxes. A separate
walk through opening output, closing input and
projection covered 42390464 writes and 1356494848
panel reads. The largest end address was 93348429824
bytes relative to the allocation. That leaves the
last 32 pages of the last handle untouched.

The step-zero comparison used seven phase tables
and sixteen lengths, with both regular shapes and
each row and sender. It covered 9945936 visits,
159134976 requests and 636539904 planes. I checked
the original step computation as well as a direct
byte address. This check and the partition, ring,
planes, host, credit, walk and bias tests detected
105 deliberately injected errors.

## Join and reuse checks

I checked the producer and consumer dependencies
for eleven sizes from 34 visits through 14784.
These included 13462 and 13463 near the full
remainder before CPU work. The modeled full opening
had 756112896 events and the regular closing had
731691264. All 22 positive walks finished without
cycles or mismatched credits. The model detected
all 28 injected errors on the 264-visit case.

The sanitized ring check covered the clear for
each of the 444 supplemental counts and tested
sixteen batch lengths, from 1585 to 709632. The
ordinary path checked 281041920 reads and the
deferred path checked 90832896. Each of the 128
fields of every tested unit was accounted for.

## Device code

Comparing against PR 1393, 56 of 65 CUDA 13.4.92
device bodies and 55 of 64 CUDA 12.8.93 bodies were
identical. On CUDA 13 the square opening stayed
at 4688 slots with 164 registers and the square
closing stayed at 3808 with 168. There were 1190
plain matrix operations, no frame and no spills.
The projection gate check caught six faults and the
ring check caught sixteen. On CUDA 12 the opening
retains the 80 bytes of frame. I checked all 64
bodies against the separate staged build.

## Official result

[Run 51254543925](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925)
for submission 149fcc85-c41d-43cd-a170-f0cdaa0dadab completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17629348431 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fiftysixruns.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fiftysixruns.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 149fcc85-c41d-43cd-a170-f0cdaa0dadab --timeout 180m --json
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
| 4bea144c | 1304.505 | 78.0907 | 0.2463 | 1412.84 | 367.40 | 66 | 1.98322 |
| 563668c5 | 1306.970 | 78.2382 | 0.2791 | 1410.81 | 366.70 | 66 | 1.98318 |
| 74263dfa | 1305.448 | 78.1472 | 0.3068 | 1411.01 | 367.15 | 66 | 1.98340 |
| 10ca0b74 | 1306.567 | 78.2141 | 0.2045 | 1413.45 | 366.60 | 66 | 1.98460 |
| 217247a2 | 1304.836 | 78.1105 | 0.4679 | 1405.95 | 367.52 | 66 | 1.98364 |
| 9382f6b4 | 1298.502 | 77.7313 | 0.5560 | 1405.54 | 368.71 | 66 | 1.98402 |
| 9a8c3e5b | 1306.394 | 78.2038 | 0.3946 | 1411.82 | 367.28 | 66 | 1.98464 |
| 4f9d842a | 1308.885 | 78.3529 | 0.8591 | 1412.84 | 366.32 | 65 | 1.98509 |
| f09f0bda | 1307.076 | 78.2446 | 1.0131 | 1410.41 | 366.21 | 64 | 1.98388 |
| d7467a27 | 1292.529 | 77.3738 | 0.6018 | 1419.32 | 367.83 | 65 | 1.98375 |
| 149fcc85 | 1307.059 | 78.2436 | 0.2170 | 1413.65 | 366.51 | 66 | 1.98512 |

The warm-ups took 6.881658595 and 6.906216702 seconds.
The five measured calls of 4,194,304 units took
6.937109493, 6.938633127, 6.923590789, 6.925286833, 6.931574783 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.016, 1305.729,
1308.566, 1308.246 and 1307.059 TOPS.
Yukon reported no failed audits in 7182.
The median was 0.691 above PR 1177,
0.017 below PR 1393 and 5.841 below the
next promotion threshold.

The final three averaged 1307.957. This
was 3.496 above PR 1393 and 1.850 above
PR 1392. They began at 53, 54 and 55 C.
No timed trial reached the next threshold.
The spread narrowed from 1.0131 to 0.2170
percent. Setup on measured runs spanned
0.713 to 0.809 seconds against more than
nine seconds in PR 1317. The result is
inconclusive on the median. I retained
the 56-grid schedule as a control for a
shorter pitch between activation planes.
