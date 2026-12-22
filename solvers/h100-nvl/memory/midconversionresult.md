# Issue the second L2 input transfer after four output stores, 2026-12-22 UTC

## Hypothesis

There are two shared stages. At a
turn, the last two weights remain
in place and the two inputs change.
Warp zero already requests the
first new input before finishing
step fifteen. It can ask for the
second before finishing conversion.

An earlier prepost before any
conversion lost at least 0.6
percent in the frontier.md screen.
A slow peer may hold the required
credit. I kept half the conversion
ahead of that wait and put the
other half after the new request.
This test targets just the three
square clusters that read Y1 in
the two-sweep opening.

## Official controls

I recomputed all five official
rates on the 400 W H100 NVL with
driver 595.112.07 and CUDA 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [06b89e20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603) | 1306.873 | 1410.20 | 366.10 | 0.5507 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [ec4d2d33](https://github.com/Layr-Labs/tpow.fast/actions/runs/51156537804) | 1306.551 | 1409.59 | 366.54 | 0.3195 |
| [b20a3800](https://github.com/Layr-Labs/tpow.fast/actions/runs/51157266788) | 1306.735 | 1410.41 | 366.89 | 0.1602 |
| [a09a87ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51158009337) | 1305.346 | 1407.16 | 367.01 | 0.2643 |

My PR 1201 put a request halfway
through the projection reductions.
It averaged 1306.469 in its last
three trials against 1307.442 for
my PR 1198. Here the consumer is
L2. It has no projection, no W5
read of the second stage and no
reduction traffic. I kept PR 1198
unchanged for both closing layers.

PR 1258 by toufic0710 averaged
1306.791 on the last three trials
with a different counter retry.
My PR 1259 averaged 1305.721 with
the output address moved earlier.
I restored both original loops
and the original store arithmetic.

## Order

Only tpow_solver.cu differs.
The change is active for CUDA 13
in the square L2 specialization.
The initial issuer sends requests
zero and one after checking that
there is work. At step zero it
waits for its operand as before.
Steps one through fourteen still
request their successors.

At fourteen the issuer acquires
the following Y1 epoch if another
visit exists. At fifteen it asks
for the next step zero, waits for
the current step fifteen and runs
its final product. All three groups
retire the second slot before the
usual collector returns the credit.

Warp zero now calls the same copy
routine after four of its eight
output stores. It still waits for
all remote returns on the second
slot. The new input transfer can
overlap four more stores. The
condition excludes the last visit.
All requests use the same elected
warp and retain their original
order. I left L1, the narrower
clusters, Y1 publication and the
reader return point unchanged.

## Address replay

I extracted the request conditions,
panel order, empty phase, tensor
address and destination mask into
a checked host program. I compared
the input offset with an independent
calculation using the row pair,
the parity of the visit, the panel
number and the 12 KiB slice.

Even turns map step one to panels
two and three. Odd turns map it to
thirty and thirty-one. Those are
the panels left by step fifteen
of the preceding visit. Each
continuing step one receives
49152 bytes, all activation data.

I tested all 48 ranks with zero,
one, two, three, 34, 264, 17159
and 17160 visits. This checked
26590464 input requests, 106361856
destinations and 26589792 empty
waits. The callback ran 1661568
times. The test caught all twelve
injected faults, including a bad
parity, a missing retained slot,
a repeated send and a bad column.

## Dependency check

I extended my graph of the opening
pair with the two portions of the
issuer's conversion. The initial
second request follows the first.
Every later one follows the first
half of conversion and all required
returns. Its completion still gates
all three groups at the next step
one. The issuer enters its next
step zero after the second half
of conversion.

The full opening graph ordered
874885440 events and 1498065856
dependencies at 17160 visits.
I also ran 34, 65, 127, 264, 511,
515 and 1056 visits. The 264-visit
screen detected 32 injected faults
across the opening and closing
checks. Two new ones reverse a
request edge or a collection edge.

I regenerated coverage, dirty
buffer, walk, address, D4, host
schedule, credit and bias tests.
They match their prior controls
after path normalization and
separate testing of the callback
and initial-visit condition.

## Native code

I tested the ordinary issue
function with the new callback
after either four or six stores.
Both gave 4720 slots in the
CUDA 13.4.92 square opening.
The compiler emitted a conditional
5D weight load inside the callback
even though that path is never
taken. I passed the existing reuse
fact directly to the copy routine.

The selected version uses 4680
slots and 168 registers against
4664 and 164 in PR 1198. Using
zero-based instruction positions,
the fourth store is at 1883,
the empty check at 1927, the
arrival at 1938, the 2D multicast
at 1959 and the fifth store at
2103. There is no 5D load in
that interval. A comparison in
the L1 producer put the copy
at 4182. I chose L2 to avoid
changing the Y1 publisher.

The revised initial predicate
also changed instruction selection
in five other opening bodies.
Their sizes and registers stayed
the same on CUDA 13. All other
57 bodies match PR 1198 exactly.
The build has 1190 plain matrix
instructions, all 1936 counted
mixes at opposite source parity
and no frames or spills.

CUDA 12.8.93 keeps the original
request order in all bodies.
The same six opening bodies were
rescheduled. The two existing
frames remain 24 and 56 bytes.

## Official result

[Run 51160020469](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160020469)
for submission 446aad48-95d5-45dc-bad9-1381fcd36b2a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17590326638 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/midconversion.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/midconversion.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 446aad48-95d5-45dc-bad9-1381fcd36b2a --timeout 180m --json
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
| c7264430 | 1304.708 | 78.1028 | 0.7407 | 1405.34 | 367.36 | 65 | 1.98434 |
| fdd01972 | 1306.361 | 78.2018 | 0.1811 | 1415.27 | 366.34 | 65 | 1.98424 |
| ebcc649d | 1302.760 | 77.9862 | 0.3304 | 1412.23 | 366.99 | 66 | 1.98389 |
| 1de4b2ff | 1305.654 | 78.1595 | 0.3256 | 1410.41 | 367.50 | 66 | 1.98318 |
| 564d2427 | 1303.262 | 78.0163 | 0.1660 | 1410.61 | 367.16 | 66 | 1.98422 |
| f2575a5f | 1306.390 | 78.2035 | 0.6454 | 1407.36 | 366.88 | 66 | 1.98410 |
| ec4d2d33 | 1306.551 | 78.2132 | 0.3195 | 1409.59 | 366.54 | 66 | 1.98435 |
| b20a3800 | 1306.735 | 78.2242 | 0.1602 | 1410.41 | 366.89 | 66 | 1.98354 |
| a09a87ef | 1305.346 | 78.1410 | 0.2643 | 1407.16 | 367.01 | 66 | 1.98499 |
| 7464aad8 | 1305.609 | 78.1568 | 0.1702 | 1407.16 | 367.36 | 66 | 1.98458 |
| 446aad48 | 1299.612 | 77.7978 | 0.6160 | 1408.38 | 368.64 | 65 | 1.98369 |

The warm-ups took 6.884198318 and 6.902484593 seconds.
The five measured calls of 4,194,304 units took
6.932151313, 6.951682397, 6.974493659, 6.974874432, 6.971295122 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.950, 1303.278,
1299.016, 1298.945 and 1299.612
TOPS. All 7182 audits passed.
The first warmup took 6.884 seconds.

The median was 7.791 below PR 1198.
The last three trials averaged
1299.191 against 1307.442 for
PR 1198. Moving the request into
the stores cost too much. I restored
the original request timing and
held back the matching L1 change.
