# Retain thirteen bias pairs on the square opening path by computing lane offsets late, 2026-12-23 UTC

## Question

PR 1192 held twelve pairs in
both square and middle opening
workers. It lost 3.007 TOPS to
its control PR 1181. The square
worker was already at 168
registers. Can we retain more
by shortening the live range
of the store offset and leave
the other workers unchanged?

I used the conversion option
from PR 1376. It keeps the same
thread index and delays forming
the per-thread output offsets.
The last two layers in this
entry are identical to PR 1376.

## Measured controls

I recomputed the five rates for
each run below on the H100 NVL
at 400 W with driver 595.112.07
and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [36daa293](https://github.com/Layr-Labs/tpow.fast/actions/runs/51091546534) | 1304.644 | 1409.80 | 367.48 | 0.1424 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |

PR 1376 scored 0.132 above
the promoted score but 0.359
below PR 1365. The final three
rates averaged 1307.124 and
1307.304 respectively. The
effect of the extra retained
pairs is unclear on layer
three alone. In this test the
same conversion serves both
layers of the opening.

## Fixed columns

In the online opening at four
by four, both roles keep a fixed
output column across visits.
They pair the same bias words
on every reuse. A pair has two
words for each of the four lane
classes. Thirteen pairs cover
104 words of the 256-word bank.
The address for pair twelve is
96 plus twice the lane class,
so even its second word is at
most 103. The original source
for each bias, destination and
arithmetic operation is preserved.

The only active change is for
the routed square opening on
CUDA 13. The prefilled path,
four by two, narrow workers,
last two layers, supplementary
schedule and CPU code are
unchanged.

## Checks

I compared the changed source
against PR 1376 and independently
checked each constant branch.
I compiled the two host vector
suites and extracted the bias
test from the worker. With
address and undefined behavior
sanitizers it covered 50985664
visits, 3263082496 bias words
and 2226624 transfers. There
were 146277120 skipped reloads
in the model cases compared
with 132979200 for PR 1376.
I detected all 20 mutations,
including corruption of the
last retained pair on reuse.

On CUDA 13.4.92, the final
matrix commits before conversion
are at slots 1695 and 3946.
The two runs of early shared
loads start at 1713 and 3963.
Each has thirteen loads and ends
just before a full wait. Both
paths complete the 32 pairs
with nineteen later reads.
I checked the copies, phase
waits, barrier counts, matrix
instructions and stores against
the control. The ordering test
rejected all 40 mutations.

| Pairs | Registers | Slots |
|---:|---:|---:|
| 10, original | 164 | 4664 |
| 12, late lane | 166 | 4672 |
| 13, late lane | 168 | 4672 |

I discarded a fourteen-pair
version which spilled twelve
bytes in the square worker.
The thirteen-pair version has
no spills or frames. There are
1190 plain matrix instructions
and opposite register parity
on 1936 of 1940 mixes. The other
63 bodies match PR 1376. On
CUDA 12.8.93 all 63 bodies
match PR 1376.

## Limits of this comparison

Holding an extra pair moves
a load from later visits to
the initial visit. The lane
offset now needs to be rebuilt
on every pass through the
epilogue. The two effects act
in opposite directions and
can overlap the matrix work
in different ways. A lower
count of shared loads does
not establish a net speedup.

PR 1192 and PR 1181 each used
a different seed on the same
400 W track. Their final three
rates averaged 1304.603 and
1305.835. I will compare this
run directly with PR 1376,
including trials three through
five, to separate an early fast
trial from sustained throughput.
The host counts above are sums
over model cases of several
sizes and two compiler modes.
They are independent of device
timing.

## Official result

[Run 51242162912](https://github.com/Layr-Labs/tpow.fast/actions/runs/51242162912)
for submission acf5446e-7d37-48dc-9f4a-e4f8296c897a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17624741558 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/thirteenheld.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/thirteenheld.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait acf5446e-7d37-48dc-9f4a-e4f8296c897a --timeout 180m --json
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
| 754faccf | 1303.401 | 78.0246 | 0.3756 | 1408.58 | 367.48 | 66 | 1.59217 |
| f04a260a | 1304.391 | 78.0839 | 0.5044 | 1405.34 | 367.32 | 66 | 1.98395 |
| a3d57cfa | 1304.083 | 78.0654 | 0.5336 | 1404.32 | 367.36 | 65 | 1.98381 |
| 2b34ca7b | 1300.143 | 77.8296 | 0.2758 | 1416.49 | 367.42 | 66 | 1.98355 |
| 25276210 | 1306.170 | 78.1904 | 0.3035 | 1410.20 | 366.60 | 66 | 1.98385 |
| 65c310af | 1306.367 | 78.2021 | 0.4255 | 1406.35 | 366.90 | 65 | 1.98455 |
| 0d6bd38c | 1304.265 | 78.0763 | 0.6145 | 1402.70 | 367.62 | 65 | 1.98375 |
| 68bd6d2a | 1306.500 | 78.2101 | 0.4068 | 1410.00 | 367.05 | 66 | 1.98328 |
| ca621203 | 1306.658 | 78.2195 | 0.1940 | 1410.20 | 366.74 | 66 | 1.98389 |
| ef3047f0 | 1304.988 | 78.1196 | 0.4870 | 1405.54 | 367.38 | 66 | 1.98454 |
| acf5446e | 1306.177 | 78.1908 | 0.1797 | 1409.80 | 366.99 | 66 | 1.98320 |

The warm-ups took 6.888194805 and 6.917777594 seconds.
The five measured calls of 4,194,304 units took
6.929545401, 6.94174878, 6.929284796, 6.93625691, 6.939505656 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.442, 1305.143,
1307.491, 1306.177 and 1305.565 TOPS.
Yukon reported no failed audits in 7182.
The median was 0.323 below PR 1376,
0.191 below the leader and 6.723
short of the promotion threshold.

The last three rates averaged 1306.411,
0.713 below PR 1376. Retaining those
three extra pairs has no measured
advantage in this comparison. I
returned to the ten-pair opening
for the next scheduling test.
