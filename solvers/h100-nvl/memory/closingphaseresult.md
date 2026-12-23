# Use a high phase bit for full closing weights and keep dense split senders, 2026-12-23 UTC

## Experiment

PR 1357 cut the opening instruction
count and lost 2.572 TOPS on the
official median. I restored the
original opening map. Here I test
the effect on the closing pair
on its own. Its starting point in
PR 1348 is a dense map without the
page placement used by the opening.
There is a real cost in both address
instructions and packing. The hope
is to recover more from keeping
weights close to the readers.

## Evidence

These are H100 NVL results on
driver 595.112.07 and CUDA 13.4.92
with a 400 W power limit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [d7cba9d0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51229146638) | 1303.786 | 1401.28 | 367.95 | 0.4156 |

PR 1181 still has my best median.
The last three timed rates of
PR 1348 average 1307.511, so I
used that as a control with the
three upper weight senders of
PR 1209 and cyclic side reads of
PR 1322. The earlier paired
layout in PR 1312 also used the
paired copy for smaller requests.
Here I keep both kinds of storage.

## Positions

The last 32 MiB of the existing
64 MiB weight workspace hold a
second pair. Its phase word lives
in a separate constant. The same
packing code runs for both pairs
with a compile time choice of
layout. With the default swap the
first role is W4 and the second
role is W3. The four column bits
occupy byte bits 12, 13, 15 and
17. The bit at position 19 is the
measured half for this 2 MiB page
XOR the column parity and role.
That controls the parity of the
address under the 0xab000 model.

| Axis | Origin | Length | Byte stride |
|---|---|---:|---:|
| X | 0 | 128 | 1 |
| Y | 32 times the low two column bits | 32 | 128 |
| Z | twice column bit two | 2 | 16384 |
| W | twice column bit three | 2 | 65536 |
| V | four times the panel plus twice the phase | 2 | 262144 |

Thus only the last coordinate
varies between panels. All eight
4 KiB pieces of a request have
the same modeled parity. The two
roles occupy disjoint halves even
when a measured half is wrong.
The dense W4 copy still supplies
the 12, 12 and 8 KiB upper pieces
and both 16 KiB lower pieces.
The cyclic W3 side reads keep
their independent start and the
same dense addresses.

## Register cost

The first builds kept an offset
live through the two split sends
and spilled. Even cutting the
six retained L4 pairs to five
left local traffic. I kept six
pairs and delayed the extraction
of the dense column with an empty
assembly constraint on the input
metadata in the upper request
helper. This also keeps all ten
L3 bias pairs.

Here are CUDA 13.4.92 results
relative to PR 1348.

| Closing worker | Old slots | New slots | Registers | Full 5D sites |
|---|---:|---:|---:|---:|
| Square | 3712 | 3864 | 168 | 17 |
| Middle | 2096 | 2184 | 155 | 11 |
| Side | 5160 | 5424 | 160 | 24 |

The extra packer has 56 slots
and 18 registers. There are 64
bodies, 57 byte identical to the
control. In three others all 25
differences are constant address
relocations. The program still
has 1190 plain matrix instructions
and all 1936 mixes have opposite
source parity. There are no
frames or spills. I checked the
order of both projection gates,
the final acquisition and release,
including six deliberate faults.
CUDA 12.8.93 still matches all
63 bodies of PR 1348.

## Host checks

I extracted the packer and
request expressions and checked
all four call sites. With each
setting of the swap flag I checked
65536 phase words, 32 panels,
16 columns and both roles. All
67108864 origins per setting
agreed with the expected page,
half and destination. I checked
every 16-byte vector in five
complete layouts per setting,
10485760 vectors in each run,
with exact single coverage.
Address and undefined behavior
sanitizers passed and the tests
caught 20 injected faults per run.

I checked the restored opening
path and repeated the side, bias
and split tests. The two schedule
checks covered 45 schedules,
30720 possible conflicts and 45056
ordered returns. They detected
51 and five injected faults.

## Official result

[Run 51232093728](https://github.com/Layr-Labs/tpow.fast/actions/runs/51232093728)
for submission 21b5570c-4968-4fb9-8e67-74d196613e94 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17620766780 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/closingphase.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/closingphase.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 21b5570c-4968-4fb9-8e67-74d196613e94 --timeout 180m --json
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
| f34d22b5 | 1306.716 | 78.2231 | 0.3652 | 1410.41 | 366.40 | 65 | 1.98416 |
| cacdbe0a | 1305.569 | 78.1544 | 0.8008 | 1412.43 | 365.99 | 65 | 1.82554 |
| 26b7d1e5 | 1306.361 | 78.2018 | 0.3202 | 1411.22 | 366.80 | 65 | 1.98419 |
| 20b96d5f | 1306.155 | 78.1895 | 0.2353 | 1410.41 | 367.11 | 66 | 1.98375 |
| 080b3cb6 | 1306.610 | 78.2167 | 0.1129 | 1411.42 | 366.26 | 66 | 1.98444 |
| d7cba9d0 | 1303.786 | 78.0476 | 0.4156 | 1401.28 | 367.95 | 66 | 1.98457 |
| 8b5d6fec | 1305.935 | 78.1763 | 0.3307 | 1409.39 | 366.75 | 66 | 1.98372 |
| 618825f9 | 1306.075 | 78.1847 | 0.2306 | 1408.18 | 366.44 | 66 | 1.98362 |
| e7286378 | 1306.493 | 78.2097 | 0.2779 | 1405.74 | 366.87 | 66 | 1.98414 |
| 15ad04c2 | 1305.987 | 78.1794 | 0.5063 | 1408.18 | 367.36 | 66 | 1.98493 |
| 21b5570c | 1302.500 | 77.9707 | 0.2818 | 1413.04 | 367.72 | 65 | 1.98419 |

The warm-ups took 6.907352316 and 6.929803967 seconds.
The five measured calls of 4,194,304 units took
6.95583462, 6.945460739, 6.951707176, 6.957109684, 6.96505782 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1302.500, 1304.446,
1303.274, 1302.261 and 1300.775 TOPS.
All 7182 audits passed. The median
was 3.868 below PR 1177, 3.858
below PR 1348 and 10.400 short
of promotion.

The last three averaged 1302.103
against 1307.511 for PR 1348.
The clock rose 3.45 MHz while
the median rate fell. In this
test the layout could not cover
the cost of the new packer and
addresses. I reverted all changes
and kept the dense W3 and W4
requests. Neither this run nor
PR 1357 supports the high phase
bit on the tested schedules.
