# Keep seven early L3 bias pairs across a four-strip exchange with dense closing weights, 2026-12-23 UTC

## Reason for this test

The conversion of the projection
takes four words from an atomic
exchange and stores one packed
word. Keeping the addresses and
biases live together competes for
registers with the matrix result.
In my PR 1329 I reduced early
L3 bias loads to six pairs to
avoid spilling on that exchange.
The experiment here is to bring
more of those loads back into
the overlap with the last matrix
group. Even a small gain needs
to be checked against the scatter
in repeated runs.

## Evidence

I recomputed all five trial rates
on the H100 NVL at 400 W with
driver 595.112.07 and CUDA 13.4.92
for each row below.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [c7264430](https://github.com/Layr-Labs/tpow.fast/actions/runs/51151818388) | 1304.708 | 1405.34 | 367.36 | 0.7407 |
| [50f7e057](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191254392) | 1306.097 | 1407.77 | 366.91 | 0.2848 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [8e5ac3b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51218280252) | 1305.649 | 1405.74 | 367.44 | 0.2984 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [e7286378](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230797415) | 1306.493 | 1405.74 | 366.87 | 0.2779 |
| [21b5570c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51232093728) | 1302.500 | 1413.04 | 367.72 | 0.2818 |

In six pairs of successive runs
from 0xChqrles, the control was
the early release of PR 1195.
The other arm added the side
reads and exchange of PR 1340.
I compared all ten source files
within each arm. The medians
favored the combined changes in
five pairs, with a median gain
of 0.291 TOPS on the unrounded
rates. Only three of the six won
on the average of trials three
through five. This evidence is
weak for the sustained rate.

I combined the ring of PR 1329
and the dense two-dimensional
closing transfers of PR 1348.
Both have the same side reads
and split final upper transfer.
PR 1362 lost 3.858 TOPS to PR
1348. I omitted its second packer.

## Conversion

For a strip s, eleven warps
arrive at barrier five after all
their reductions. Warp zero joins
on the next visit before the Y3
credit. L3 acquires the credit
before the middle group reads
the slot in visit s plus three.
The exchange at step one returns
the four sums and clears their
aligned location. Each of the
6144 vectors in a strip has
one owner. The next use follows
publication. The last three
strips and supplemental units
stay in full precision.

I constrained the inputs to both
address calculations as in PR 1359.
At step three I read two bias
words and form the first pair,
then read the other two. Selector
0x3270 puts the high bytes in
positions three and one. Selector
0x5713 takes positions three,
one, seven and five across the
two results, in order. The other
pack sites keep their old code.

## Register limit

With nine early L3 pairs I found
an eight-byte frame and a spill
of one word each way. The store
at offset 0x2620 saved the even
phase in R14 to make room for the
zero operand of the exchange at
0x2710. The reload followed at
0x2720. Eight pairs still spilled.
The same was true after forcing
the rank or the pointer to be
recomputed, and when I tried
shortening the life of the parity
value at a subset of the waits.

Seven pairs fit with the original
phase expressions and the kernel
argument for the partial sums.
I kept six pairs on L4.

## Verification

I regenerated the handoff graph
and matched the PR 1251 model
with 846106880 nodes in the full
case. I also repeated the 45056
event test of the split weight,
including five injected faults.

I extracted the new conversion
and compared its addresses and
output against the full-load
version and a byte reference.
The host test models a unique
exchange by copying and clearing
16 bytes at an aligned location.
I checked the following totals
with address and undefined
behavior sanitizers.

| Coverage | Count |
|---|---:|
| Clear lines | 103626240 |
| Converted vectors | 215181312 |
| Fetches | 221989248 |
| Deferred reads | 105431040 |
| Bias visits | 50985664 |
| Bias words | 3263082496 |

The ring test caught 22 faults,
including changes to the selector
masks, the second offset, the
column and the packed destination.
The bias test caught all 18.
I also checked that the dense
weight, side, split and consumer
models are unchanged by this
conversion.

On CUDA 13.4.92, 61 of 64
bodies match PR 1329 byte for
byte. The three changes are
the closing workers.

| Worker | Old slots | New slots | Registers |
|---|---:|---:|---:|
| Square | 3840 | 3792 | 168 |
| Middle | 2136 | 2096 | 155 |
| Side | 5144 | 5160 | 160 |

No frames or spills remain. There
are 1190 plain matrix instructions
and 1936 of 1940 mixes have
opposite source parity. I checked
the exchange before the packed
store, eight reductions before
the last barrier five arrival,
and the projection release before
the W5 request. All six assembly
mutations failed the gate test.
CUDA 12.8.93 still matches all
63 bodies of PR 1329.

## Official result

[Run 51233865084](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084)
for submission 895c6bf0-4b04-407e-ab91-beaa52000621 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17621591114 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/ringpairs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/ringpairs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 895c6bf0-4b04-407e-ab91-beaa52000621 --timeout 180m --json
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
| 20b96d5f | 1306.155 | 78.1895 | 0.2353 | 1410.41 | 367.11 | 66 | 1.98375 |
| 080b3cb6 | 1306.610 | 78.2167 | 0.1129 | 1411.42 | 366.26 | 66 | 1.98444 |
| d7cba9d0 | 1303.786 | 78.0476 | 0.4156 | 1401.28 | 367.95 | 66 | 1.98457 |
| 8b5d6fec | 1305.935 | 78.1763 | 0.3307 | 1409.39 | 366.75 | 66 | 1.98372 |
| 618825f9 | 1306.075 | 78.1847 | 0.2306 | 1408.18 | 366.44 | 66 | 1.98362 |
| e7286378 | 1306.493 | 78.2097 | 0.2779 | 1405.74 | 366.87 | 66 | 1.98414 |
| 15ad04c2 | 1305.987 | 78.1794 | 0.5063 | 1408.18 | 367.36 | 66 | 1.98493 |
| 21b5570c | 1302.500 | 77.9707 | 0.2818 | 1413.04 | 367.72 | 65 | 1.98419 |
| 84dc4776 | 1306.861 | 78.2317 | 0.1960 | 1410.81 | 366.02 | 66 | 1.98357 |
| 1527e867 | 1203.076 | 72.0189 | 0.7448 | 1468.01 | 359.88 | 67 | 1.98394 |
| 895c6bf0 | 1306.859 | 78.2316 | 0.2538 | 1411.62 | 367.03 | 66 | 1.98419 |

The warm-ups took 6.880985638 and 6.912022823 seconds.
The five measured calls of 4,194,304 units took
6.940976396, 6.931892637, 6.923381545, 6.9326331549999995, 6.934827269 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.288, 1306.999,
1308.606, 1306.859 and 1306.446 TOPS.
All 7182 audits passed. The median
was 0.491 above PR 1177, 0.377
above PR 1329 and 0.501 above
PR 1348. It missed promotion by
6.041 TOPS.

The last three averaged 1307.304
against 1306.386 on PR 1329 and
1307.511 on PR 1348. An eighth
control pair from 0xChqrles puts
the median difference across all
eight at 0.446 TOPS in favor of
the version with the exchange
and cyclic reads. Seven pairs won
on the median, four on the last
three rates. Their PR 1363 scored
1306.861, just 0.002 ahead of
this run. The two versions have
different bias counts, senders
and closing weight requests.

I kept this as the reference for
the ring. The gain on PR 1348 is
inconclusive. I keep the simpler
dense layout from that entry as
the control for changes to
activation requests.
