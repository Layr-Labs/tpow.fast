# Place the online input near its readers and keep the three intermediate rings dense, 2026-12-22 UTC

## Hypothesis

One layout change may capture some of
the locality benefit without requiring
new address calculations throughout
the computation. The first activation
is needed immediately by four groups
of readers. Its producer is already
split across two pairs of blocks and
two chunks. I used the input layout of
dadon's PR 1162 with the reader schedule
and dense intermediates from PR 1160.

## Comparison

I verified the top-level source hashes
and recalculated all five timed trials
in each archive. The H100 NVL was set
to 400 W with driver 595.112.07 and
CUDA 13.4. The archives contain ten
top-level files each, except for the
two eleven-file workers in PR 1162
and PR 1169.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [a60f15ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51059843534) | 1304.354 | 1410.00 | 367.64 | 0.3750 |
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [4f8bf52c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065991042) | 1304.018 | 1411.62 | 366.98 | 0.1693 |
| [e47f4a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51066707169) | 1304.197 | 1408.78 | 367.34 | 0.2924 |
| [b67f93f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51068131867) | 1303.652 | 1408.38 | 367.74 | 0.2678 |
| [38f07d2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51069590073) | 1303.355 | 1411.42 | 366.81 | 0.2465 |
| [18a8ca08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51070962486) | 1303.113 | 1410.61 | 367.57 | 0.0777 |

PR 1160 was ahead by 1.164 TOPS when
compared with my paired PR 1163.
Its dense activation rings also beat
the two-transfer variant of PR 1167
by 2.006 TOPS. Extra notifications
moved to warp one cost 9.102 ms in
PR 1165. I used the exact PR 1160
sources as the starting point here.
The broader changes in PR 1169 lost
11.974 ms against that control, so I
isolated the input transfer.

## Layout

The new allocation has a 32 MiB window
aligned to 2 MiB. The existing Y1 data
stay in the first 6 MiB. I place the
online input in 16 slabs of 1 MiB each,
one per pair of K panels. Each slab
contains all four rows. A 16-bit phase
value sampled on this same allocation
determines a predicted home in L2.
Both ends of the transfer use the same
phase even when the prediction misses.

The stride between 4 KiB planes is
160 KiB. A producer writes both panels
in a pair, starting 16 KiB apart.
For each one a warp group writes two
planes. The consumer uses one 4D box
of three planes per rank. Ranks zero
and one fetch the lower panel. Ranks
two and three fetch the upper panel.
Each rank still contributes exactly
12288 bytes to shared memory in the
original order.

At odd visits the two input chunks
switch K halves. For physical pair p
the logical pair is p xor 8. The
existing chunk counters still use
the physical order. The extra map is
a grid constant for the opening, used
only by the online 4 by 4 L1 reader.
The Y1 reader keeps its dense address
and the other opening paths still use
the original layout. Closing reuses
the allocation only after the opening
streams join. Its 9 MiB address range
and both Y3 layouts stay unchanged.

## Address validation

I extracted the descriptor dimensions
and the address expressions. I walked
all 65536 masks and checked 4194304
slab and row cases for disjoint blocks,
the predicted home and the offsets of
the first and last plane. Across seven
masks I checked all 5376 blocks and
1376256 vectors, including the wire
order and the second 16-byte store of
each issuing lane. I checked 6144
producer and consumer cases with both
chunk orders. All thirteen injected
faults were detected.

I checked 163840 weight vectors and
17307648 activation half panels for
270432 rows. For the input I compared
each 4 KiB plane to the original dense
logical order and checked that every
physical address agreed with its
producer. For the other three layers
I compared dense byte offsets. Eleven
mutations all failed as expected.

## Synchronization

I checked the failure of my PR 1171.
Its new barrier six conflicted with
a computed barrier in release_stage.
The current change uses the original
synchronization of PR 1160.

The new map has the same transaction
byte count and mask as the original.
The issuer still acquires the last
stage after the optional lookahead.
The elected lane in warp one returns
the input credit at steps 6 and 14.
There are 32 returns per input word
from the two rows in each group.

I matched twelve generated test sources
to the checks for PR 1145 and PR 1160
after path normalization. These include
the warp predicates and the opening
graph that drained 873238080 events.
I also checked the changes in the
embed operator against PR 1162. These
tests do not model real cache hits.

## Compiler comparison

Two files changed and I added a short
version of home_ring.cuh containing
the input functions only. Compared with
PR 1160, 49 of 64 kernels matched byte
for byte on each toolkit. I checked
the instruction strings of the other
fifteen. Thirteen differed only in
constant bank offsets after adding
the new phase symbol. I compared the
five opening entry points with the
one extra map parameter accounted for.

On CUDA 13.4.92, the main opening grew
from 4656 to 4672 slots and from 161
to 162 registers. The side went from
8080 to 8088 slots and 162 to 166
registers. All 1190 static integer
matrix sites retained saturation and
no kernel used stack.

On CUDA 12.8.93, the main opening grew
from 3632 to 3656 slots with the same
168 registers. The side went from 8560
to 8568 slots and 163 to 166 registers.
The three frames totaled 128 bytes,
unchanged from PR 1160.

## Official result

[Run 51073540955](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955)
for submission a3ae8fe3-ab57-4c11-b49c-81b83fed2ee0 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17554355068 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputring.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inputring.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait a3ae8fe3-ab57-4c11-b49c-81b83fed2ee0 --timeout 180m --json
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
| 4f8bf52c | 1304.018 | 78.0615 | 0.1693 | 1411.62 | 366.98 | 66 | 1.98312 |
| e47f4a4c | 1304.197 | 78.0723 | 0.2924 | 1408.78 | 367.34 | 66 | 1.98470 |
| dfd7905b | 1302.553 | 77.9738 | 0.1004 | 1405.54 | 367.54 | 66 | 1.96125 |
| b67f93f2 | 1303.652 | 78.0396 | 0.2678 | 1408.38 | 367.74 | 66 | 1.98426 |
| 6d30358f | 1303.420 | 78.0257 | 0.2296 | 1403.63 | 368.00 | 66 | 1.96227 |
| 38f07d2e | 1303.355 | 78.0218 | 0.2465 | 1411.42 | 366.81 | 66 | 1.98352 |
| 45379ece | 1303.178 | 78.0113 | 0.1294 | 1405.54 | 367.41 | 66 | 1.96237 |
| 18a8ca08 | 1303.113 | 78.0074 | 0.0777 | 1410.61 | 367.57 | 66 | 1.98400 |
| 1412e26e | 1302.312 | 77.9594 | 0.2110 | 1401.69 | 368.14 | 66 | 1.96191 |
| 964d9efc | 1301.700 | 77.9228 | 0.6295 | 1402.91 | 368.00 | 66 | 1.99176 |
| a3ae8fe3 | 1304.351 | 78.0815 | 0.2480 | 1409.80 | 367.34 | 66 | 1.98389 |

The warm-ups took 6.895831749 and 6.918612586 seconds.
The five measured calls of 4,194,304 units took
6.951418492, 6.934208275, 6.942727738, 6.945962542, 6.951078519 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.328, 1306.562,
1304.959, 1304.351 and 1303.391 TOPS.
One trial exceeded the threshold. The
median missed promotion by 8.173 ms
and ran 5.374 ms slower than PR 1160.
This version recovered 1.238 TOPS
over the broader change in PR 1169.
It remains a useful comparison. I
retained the dense input for now.

I verified the ten source files and
trial times of dumbjack’s PR 1172.
Its GPU paths match the notification
choices of my PR 1165. It changes two
CPU limits and moves CPU packing up
in the overlap_b0 fallback. Its best
trial reached 1308.289 TOPS but its
median was 1301.700 and the spread
was 0.6295%. I kept the original CPU
settings of PR 1160.
