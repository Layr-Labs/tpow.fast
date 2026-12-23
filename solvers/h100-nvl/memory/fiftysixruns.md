# Process 56 grids per grouped allocation and shift four strips to the regular closing workers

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
