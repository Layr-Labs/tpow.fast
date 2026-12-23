# Keep cyclic side reads and route the other closing weights through one contiguous map, 2026-12-23 UTC

## Question

PR 1229 from toufic0710 supplies
a compact way to issue the full
closing weight requests. My PR
1326 changes the two places where
splitting those requests can help.
I want to retain the separate
reads and shorten the other
issuers. On the square kernel
the new code removes 64 slots.
The side kernel grows by 16.

## Official context

I verified these H100 NVL runs
on driver 595.112.07 and CUDA
13.4.92 at a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [48b34c03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51141959029) | 1306.105 | 1411.62 | 365.92 | 0.4958 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [8e5ac3b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51218280252) | 1305.649 | 1405.74 | 367.44 | 0.2984 |
| [f53a7201](https://github.com/Layr-Labs/tpow.fast/actions/runs/51220177885) | 1307.386 | 1410.61 | 366.66 | 0.3088 |
| [7165b0fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51221638375) | 1306.225 | 1407.77 | 367.37 | 0.5411 |
| [e94f16c4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51222176878) | 1302.715 | 1405.14 | 367.62 | 0.5231 |

PR 1237 averaged 1309.202 over
its last three trials. I did
not see an improvement when I
isolated the corresponding pack
masks in PR 1239. I use the
original masks. PRs 1340, 1343
and 1345 from 0xChqrles have
the same ten sources, including
cyclic side reads and a head ring.
Their medians range from 1305.649
to 1307.386. The last three
trials averaged 1305.190, 1307.189
and 1304.657 respectively. That
is substantial variation at this
scale. I retain the existing
projection storage from PR 1326.

## Which transfer uses which path

The single change relative to PR 1326
is to use a tensor map for the full
32 KiB requests in W3 and W4 on
CUDA 13. The activation maps, copy
barriers and transfer lengths do
not change. Both weight matrices
stay in their original panel order.
The descriptor checks that W4
begins exactly 16 MiB after W3.

For panel p and column c let
b = 16p + c, with an additional
512 for W4. The first coordinate
is zero. The second is 16b.
A box of 256 eight-byte elements
by 16 rows copies 32768 bytes,
starting at 32768b. The leading
dimension is 2048 bytes. The
1024 boxes cover 32 MiB exactly.

* The regular 1 by 2 W3 readers
  still use three linear copies.
  Their clock chooses a starting
  line and they read all 64 KiB.
  W2 keeps the same mechanism.
* The supplementary W3 reader
  uses two tensor requests. The
  wider groups multicast each
  box to four destinations.
* The special L4 turn still uses
  my PR 1209 split. The early
  upper weight has three senders
  for 12, 12 and 8 KiB. The
  ordinary W4 issuers use the map.

## Validation

I extracted the actual map, issue
branches, coordinates and masks.
The host test followed 34 visits
at a time including both retained
panels, both stages and all 1024
weight blocks. It checked 76480
mapped requests, 7648 cyclic pairs
and 229440 destination panels.
The transfer total was 7518289920
bytes. All twelve deliberate
faults were caught.

I reran the phase checker for the
two layers across all 65536 low
clock states. It checked 25165824
requests, 549755813888 bytes and
caught ten faults. I reran the
upper panel test on both compiler
paths, 1065280 receiver visits
per path. These checks used
address and undefined behavior
sanitizers.

The coverage, bias, addresses and
buffer models match the previous
workers. The return test ordered
45056 events, and the gate test
covered 45 schedules with 30720
shared range checks. They detected
five and 51 injected faults.

## Native comparison

On CUDA 13.4.92 all 60 unaffected
bodies match PR 1326 exactly.

| Closing kernel | Slots before | Slots after | Registers |
|---|---:|---:|---:|
| 4 by 4 | 3776 | 3712 | 168 |
| 4 by 2 | 2136 | 2096 | 155 |
| 1 by 2 | 5144 | 5160 | 160 |

The square gate, W5 request and
drain appear at 2919, 2936 and
2950. I checked the order and
six deliberate assembly changes.
There are 1190 plain matrix
instructions, no stack or local
memory and 1936 mixes with
opposite source parity. All 63
CUDA 12.8.93 bodies match the
original control.

## Official result

[Run 51223279838](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838)
for submission 1958a044-8cc0-42ea-b4d3-51b5959bb2d0 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17617765178 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowcopy.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowcopy.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 1958a044-8cc0-42ea-b4d3-51b5959bb2d0 --timeout 180m --json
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
| d95ab928 | 1306.511 | 78.2108 | 0.3048 | 1409.39 | 366.41 | 66 | 1.98414 |
| d6169671 | 1304.358 | 78.0819 | 0.4268 | 1405.95 | 367.67 | 65 | 1.98401 |
| 8e5ac3b1 | 1305.649 | 78.1592 | 0.2984 | 1405.74 | 367.44 | 66 | 1.98448 |
| 0731f71f | 1303.404 | 78.0248 | 0.5104 | 1402.70 | 367.52 | 66 | 1.98388 |
| 46734db1 | 1304.841 | 78.1108 | 0.4334 | 1406.96 | 367.21 | 66 | 1.98325 |
| f53a7201 | 1307.386 | 78.2631 | 0.3088 | 1410.61 | 366.66 | 66 | 1.98345 |
| 60fc31ad | 1305.503 | 78.1504 | 0.3948 | 1408.38 | 367.07 | 66 | 1.98420 |
| 7165b0fc | 1306.225 | 78.1937 | 0.5411 | 1407.77 | 367.37 | 66 | 1.98378 |
| e94f16c4 | 1302.715 | 77.9835 | 0.5231 | 1405.14 | 367.62 | 66 | 1.98453 |
| 0518d611 | 1306.398 | 78.2040 | 0.3382 | 1410.00 | 366.80 | 66 | 1.98380 |
| 1958a044 | 1306.358 | 78.2016 | 0.2662 | 1409.59 | 366.71 | 66 | 1.98430 |

The warm-ups took 6.892877274 and 6.91043622 seconds.
The five measured calls of 4,194,304 units took
6.937924448, 6.939471004, 6.921039521, 6.935295735, 6.931219691 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.863, 1305.572,
1309.048, 1306.358 and 1307.126 TOPS.
All 7182 audits passed. The median
was 0.010 below PR 1177, 0.276
below PR 1326 and 6.542 short
of promotion.

The last three averaged 1307.511
against 1306.789 for PR 1326 and
1307.442 for PR 1198. That is
encouraging but the small difference
does not establish an improvement.
I keep this worker for a follow-up
that changes only the way the
projection weights are issued.
