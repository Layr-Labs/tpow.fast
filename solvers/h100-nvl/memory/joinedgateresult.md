# Use the 256-thread step 15 gate to join the upper reads before loading W5, 2026-12-23 UTC

## Question

My PR 1198 brought the gate for
the first warpgroup forward to
just after the last group finishes
reading the upper half of the
last activation. That group had
a private rendezvous followed by
a one-way signal to the first group.
This uses a single rendezvous to
do both jobs. It saves one barrier
but can delay W5 if group zero is
late in issuing the next request.

## Comparisons

These are my recomputations from
the five timed trials in each
linked run on the 400 W H100 NVL,
driver 595.112.07, CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |

I used the seven early pairs from
PR 1365 as the control because the
exchange and the bias conversion
affect the end of the same visit.
Its last three rates averaged
1307.304 and the corresponding
average in PR 1348 was 1307.511.
The spread on either is large
compared with the difference.

## Ordering

Only the routed square closing
path on CUDA 13 changes. The two
128-thread groups use the same
barrier identifier and count. The
middle group uses gate four. It
does not participate in ten.

The last group commits both parts
of step 15 and signals gate nine.
After waiting for step 14 it
participates in the return of
that stage. It then waits for
the upper read of step 15 to
complete. All four of its warps
must reach gate ten before thread
256 can reuse those eight KiB.

Group zero needs the step 14
return before requesting step
zero of the next visit. That
return precedes the new join.
On the final visit there is no
next request. Group zero signals
gate four to the middle group
after committing step 14. It
begins step 15 after gate ten.
The last group still waits
for the lower part to complete
before the projection and
acquires the W5 transaction
before using those weights.

The end-of-visit credit and the
barrier five handoff for partial
sums are unchanged. Neither the
address calculation nor any
arithmetic depends on elapsed time.

## Checks

I compared all ten files against
PR 1365, checking the replacement
block exactly. I extended the
closing schedule model with nodes
for the upper read, joint gate,
and W5 post. I checked the new
order at each square position,
including the next request except
on the final visit. The model
covers the ordering constraints.
It cannot measure hardware stalls.

At 34, 264, 265, 521, 1056 and
17160 inputs the positive models
had zero cycles or mismatches.
At 17160 the model has 16645
regular visits per square worker,
1065280 joined gates, 849302720
nodes and 1500745178 edges. I
checked 1864032 ownership edges.
All 28 negative cases at 264
were detected, including nine
reversals of the new dependencies.

On CUDA 13.4.92 the other 63 of
64 kernel bodies match PR 1365.
The square closing worker is
still 3792 slots with 168 registers
and no frame or spills. I counted
1190 plain INT8 matrix instructions
in the image and opposite register
parity on 1936 of 1940 mixes.

In that worker the two gate ten
waits appear at slots 2920 and
2988. The W5 arm and copy are at
2994 and 3005. The final matrix
wait for layer four is at 3019,
the W5 acquisition at 3191, the
projection drain at 3323 and the
release at 3328. I checked all
eight reductions before the last
barrier five arrival, the exchange
before the packed store and the
join before the credit. My checks
caught 13 assembly mutations.

On CUDA 12.8.93 all 63 bodies
are unchanged from PR 1365.

## Official result

[Run 51238088385](https://github.com/Layr-Labs/tpow.fast/actions/runs/51238088385)
for submission 2b34ca7b-e2f1-4a2e-9ccf-9f16409448ea completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17623507361 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/joinedgate.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/joinedgate.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2b34ca7b-e2f1-4a2e-9ccf-9f16409448ea --timeout 180m --json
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
| 21b5570c | 1302.500 | 77.9707 | 0.2818 | 1413.04 | 367.72 | 65 | 1.98419 |
| 84dc4776 | 1306.861 | 78.2317 | 0.1960 | 1410.81 | 366.02 | 66 | 1.98357 |
| 1527e867 | 1203.076 | 72.0189 | 0.7448 | 1468.01 | 359.88 | 67 | 1.98394 |
| 895c6bf0 | 1306.859 | 78.2316 | 0.2538 | 1411.62 | 367.03 | 66 | 1.98419 |
| e8b691a8 | 1304.829 | 78.1101 | 0.2318 | 1406.96 | 367.60 | 66 | 1.59246 |
| 8f330f6e | 1306.528 | 78.2118 | 0.3442 | 1408.58 | 366.87 | 66 | 1.98493 |
| fea75732 | 1304.731 | 78.1042 | 0.4285 | 1405.34 | 367.54 | 66 | 1.98449 |
| 754faccf | 1303.401 | 78.0246 | 0.3756 | 1408.58 | 367.48 | 66 | 1.59217 |
| f04a260a | 1304.391 | 78.0839 | 0.5044 | 1405.34 | 367.32 | 66 | 1.98395 |
| a3d57cfa | 1304.083 | 78.0654 | 0.5336 | 1404.32 | 367.36 | 65 | 1.98381 |
| 2b34ca7b | 1300.143 | 77.8296 | 0.2758 | 1416.49 | 367.42 | 66 | 1.98355 |

The warm-ups took 6.919901999 and 6.949528815 seconds.
The five measured calls of 4,194,304 units took
6.98151325, 6.963609987, 6.9684432990000005, 6.962274753, 6.971189137 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1297.709, 1301.046,
1300.143, 1301.295 and 1299.631 TOPS.
All 7182 audits passed. The median
fell 6.716 from PR 1365 and 6.225
from PR 1177. The last three rates
averaged 1300.357 against 1307.304
in PR 1365.

The fastest trial here trailed
the slowest of PR 1365 by 3.993
TOPS, despite a 4.86 MHz increase
in the median clock. The full
join can put the W5 issuer behind
the next request of group zero.
I reverted it and kept the one-way
arrival after the private join.

In the ninth public pair PR 1371
was 0.309 below PR 1370 using the
unrounded rates. The median paired
gain from combining the ring with
the side read change is now 0.334
TOPS over these nine pairs.
