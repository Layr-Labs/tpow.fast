# Multicast the projection weights after four releases on the square route, 2026-12-23 UTC

## Question

PR 1209 splits the upper part of the last layer four weight
over three senders. Its projection still requests an 8192 byte
W5 slice separately at every regular reader. Four readers
agree on the column. This tests sending it once to all four.
For a square cluster this cuts requested source bytes from
131072 to 32768 per visit. All 131072 bytes must still arrive.
There is no assumption of a corresponding reduction in DRAM
traffic. The small W5 table may already be cached.

The [w2_w5_mcast observation recorded by 0xChqrles](https://github.com/Layr-Labs/tpow.fast/blob/6d1c2a2752dcc41ee348fb6479dceace92eeeb87/solvers/h100-nvl/memory/README.md#L1487)
reports a loss of 0.311 TOPS with an efficiency increase on
an earlier schedule. A clock difference of 2.5 MHz makes
that one comparison hard to interpret. I tried this here
after moving the gate ten release ahead of the request and
splitting the last upper weight. A late fourth receiver or
the extra barrier could still eat the entire saving.

## Sequence

I left the lower groups free to start their other work.
Group two waits for the upper X to retire, joins on three
and arrives at ten. Thread 256 registers 8192 bytes on the
existing projection barrier. It then releases the sender
through a separate word at byte 229432. This is the last
aligned doubleword before the two bias arrays. Initialization
uses the existing cluster rendezvous. No other path uses
this word.

The owner is the lowest physical rank of a pair and its
reflection around rank 15. It acquires all four arrivals
for the current parity. The four masks are c003, 300c,
0c30 and 03c0 in hex. Each receiver gets the same 8192
bytes at offset 188416 and completes the transaction at
its local barrier at 231488. The transaction follows
the [PTX multicast rules](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-cp-async-bulk).
The projection consumes this weight only after that wait.
The final join of the projection protects the next use
of the region. A receiver cannot reach the next vote
until the sender has passed the current wait and sent
the current payload.

I used the hardware coordinates late as in PR 1312.
Keeping the packed metadata live into the transfer
spilled eight bytes. No extra storage is needed for
the final implementation. This uses all six retained
layer four bias pairs and ten layer three pairs.

## Official comparison runs

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [62b09176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51135237996) | 1305.750 | 1405.14 | 366.34 | 0.1626 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [46c2e300](https://github.com/Layr-Labs/tpow.fast/actions/runs/51213302326) | 1304.355 | 1408.18 | 366.31 | 0.8763 |
| [2ff84c87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51215246311) | 1303.767 | 1405.34 | 367.68 | 0.2205 |

I restored both compact activation rings after the last two
placement tests. The direct control here is 57d09149.
The CPU, batch size, opening, middle, side, arithmetic,
output and audit paths are unchanged.

## Checks

I compiled the actual grouping helper with instrumented
operations under address and undefined behavior sanitizers.
Across four possible logical column groups, seven physical
positions, sixteen ranks and 16645 visits the model saw
7456960 releases and 1864240 transfers. An alternative
using adjacent pairs sent 3728480. This count covers
all placements in the test. It is not a trace of a job.
Every sender mask matched exactly the ranks voting for
it. I checked the address, length, phase, pitch, source,
alignment, destination and barrier. Both models caught
twelve injected errors each.

The sixteen-rank ordering test checked 1600 precedence
relations over four visits and sorted 74752 events over
128 visits. It caught eleven faults. The separate last
weight test ordered 45056 events and caught five faults.
I rechecked all 30720 alias cases, the 45 schedules
and 51 faults, bias sources, opening coverage, returns
and reuse. Both host vector suites passed.

CUDA 13.4.92 changes only one of 63 native bodies versus
PR 1209. The square closing body grows from 3776 to
3816 instruction slots with 168 registers. The paired
alternative needed 3824 slots. I verified the gate release,
local registration, release, owner wait, multicast, later
acquire, head instructions and final join in the binary.
Ten deliberate changes to that check failed as expected.
There are 1190 plain matrix instructions, no stack frames
or spills and 1936 mixes with opposite source parity.
All 63 bodies on CUDA 12.8.93 are byte identical to the
control including both existing stack frames.

## Official result

[Run 51216430354](https://github.com/Layr-Labs/tpow.fast/actions/runs/51216430354)
for submission 8cf713d2-fae6-4ec6-af1e-e9802e20a361 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17614406465 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/columnweights.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/columnweights.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 8cf713d2-fae6-4ec6-af1e-e9802e20a361 --timeout 180m --json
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
| b399f29a | 1292.041 | 77.3446 | 0.6265 | 1413.24 | 369.50 | 65 | 1.98386 |
| 30aa5e18 | 1307.035 | 78.2422 | 0.5252 | 1413.65 | 366.04 | 65 | 1.98438 |
| a4c7aa61 | 1306.482 | 78.2091 | 0.3055 | 1410.00 | 367.23 | 65 | 1.98424 |
| 93db592c | 1303.695 | 78.0422 | 0.2725 | 1405.95 | 367.41 | 66 | 1.98432 |
| 99bf584b | 1305.458 | 78.1477 | 0.5267 | 1406.96 | 366.93 | 66 | 1.98449 |
| 46c2e300 | 1304.355 | 78.0817 | 0.8763 | 1408.18 | 366.31 | 65 | 1.98473 |
| c1bc5e92 | 1296.500 | 77.6115 | 0.4977 | 1402.70 | 368.77 | 65 | 1.98334 |
| 21013148 | 1305.044 | 78.1229 | 0.3862 | 1408.18 | 366.90 | 66 | 1.98483 |
| 2ff84c87 | 1303.767 | 78.0465 | 0.2205 | 1405.34 | 367.68 | 66 | 1.98444 |
| 7958b949 | 1303.730 | 78.0443 | 0.4506 | 1405.34 | 364.39 | 65 | 1.98399 |
| 8cf713d2 | 1305.325 | 78.1398 | 0.1986 | 1406.55 | 367.42 | 66 | 1.98393 |

The warm-ups took 6.891651518 and 6.91462721 seconds.
The five measured calls of 4,194,304 units took
6.940780206, 6.949824275, 6.936028745, 6.936594609, 6.943365894 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.325, 1303.627,
1306.219, 1306.113 and 1304.839 TOPS.
All 7182 audits passed. The median
was 1.043 below PR 1177, 2.262
below PR 1209 and 7.575 short
of promotion.

The last three averaged 1305.724,
1.568 below PR 1209. The reported
clock was also lower by 5.07 MHz.
The reduced number of requests did
not produce a higher score. I
cannot separate the extra wait
from the clock effect in one run.
I restored the per-reader copies.
