# Send layer three rows early in the two narrow cluster shapes, 2026-12-22 UTC

## Hypothesis

The outer columns can hold up
the closing layers. They share
each input across two columns
and one side block has to read
an entire weight panel itself.
Can some of this traffic start
before the last group finishes
the previous visit?

I tested the reordered boundary
from LotorSec in PR 1285 twice
with the early release of PR 1198.
My isolated layer four in PR 1296
and isolated opening in PR 1299
both trailed the parent. I have
restored both parts and applied a
separate test to the two narrow
regular producers on layer three.
The earlier timings discussed in
4875ad05 and 41e4240f motivate
looking at these columns. The
full schedule has since changed
and the limiting group may have
changed with it.

## Measured references

I checked all five trials on each
of these official 400 W H100 NVL
runs with CUDA 13.4.92 and driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [085cc210](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177803290) | 1304.285 | 1406.15 | 367.03 | 0.3624 |
| [af9ec309](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185802679) | 1305.067 | 1406.55 | 367.12 | 0.1949 |
| [d84b500c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187835866) | 1305.001 | 1405.74 | 367.08 | 0.3237 |

The last three trials averaged
1307.442 on PR 1198, 1304.800
on PR 1285, 1305.212 on PR 1296
and 1305.154 on PR 1299.
I want to separate the cost of
these extra barriers from any
benefit of starting the narrow
input transfers early.

## Layer three schedule

The 4 by 2 middle cluster and
the four 1 by 2 regular pairs
on CUDA 13 use the split packets.
I kept the square producers on
their earlier order with ten
bias pairs in registers. The
supplemental path, five moved
strips, layer four, both opening
layers and the host work follow
PR 1198. I restored the original
fallback for the layer four gate.

The input comes from the completed
layer two output. Its visit index
uses a wide offset. The two
weight half panels in the middle
come from different ranks of the
same column. A side rank reads
its entire weight panel in one
operation. For steps two and
fifteen the first arrival supplies
the first weight panel and rows
96 through 191 of its input.
Group two can start on that
arrival. The rest of step two
also brings the bias on visit zero.
I kept six bias pairs for the
middle and four for the side.

At the end of the visit, group
one and two vote on rows 64
through 191 of the slots for
steps zero and one of the next
visit. Group one posts the first
of those packets and group zero
posts the second. Group zero
returns its remaining 64 rows
after it has finished reading.
The last packet for step one
follows the conversion. There
is no request past the last visit.

The output still has a reader.
The final arrival for step fifteen
waits until the prior page is free.
Each layer four reader returns
one credit after step eleven
has arrived. Warp one now makes
the three-credit publication after
a full block join during step
zero of the next visit. The
last visit still publishes from
each group after conversion.

## Checks

I verified the shared packet
functions and stage macro against
PR 1299. I took the actual layer
three addresses and the code
for requests and votes, replaced
the transfer instructions with
checks and compared 256-byte
pieces to independent offsets.
I covered the middle and four
paired rows through 17160 visits,
including addresses above 4 GiB.
The checks counted 2196416 byte
claims, 2745536 data packets,
5491072 deliveries, 823680
weight requests and 3294656
votes. All thirty deliberate
errors were detected.

I modeled the narrow producers,
the output publications, the
three reader shapes, both slots
and the reuse barriers. Across
twenty schedules the model
checked 82716 ordering relations
and caught 110 faults. Some
removed edges still had another
path. The model abstracts the
arrival of the other producers
and the timing of the device.
The separate gate ten check
covered 45 schedules and detected
51 errors. I matched the existing
outer coverage, ring and packing
tests. The shared and register
bias checks covered 50985664
visits with eighteen errors caught.

## Compiler limits

All 63 functions on CUDA 12.8.93
match PR 1198. This retains its
existing C7519 message. On CUDA
13.4.92 only two bodies change.
The middle uses 161 registers
and 2560 static slots. The side
uses 164 and 5352. I checked the
join counts and wait sites.
All 1936 inspected mixes use
opposite operand parity. There
are no spills or C751 diagnostics
in that build.

I excluded the square layer three
variant. When keeping the layer
four body from PR 1198 I saw
spills even with fewer pairs or
separate producer instantiations.

## Official result

[Run 51190605284](https://github.com/Layr-Labs/tpow.fast/actions/runs/51190605284)
for submission 216f226e-f5af-4a41-89f4-9ea51b7680a9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17603157280 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/edgerows.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/edgerows.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 216f226e-f5af-4a41-89f4-9ea51b7680a9 --timeout 180m --json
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
| 5e049300 | 1306.475 | 78.2086 | 0.2391 | 1408.78 | 367.15 | 66 | 1.98453 |
| b14b5f85 | 1304.482 | 78.0893 | 0.3483 | 1408.78 | 367.28 | 66 | 1.98329 |
| 643145bd | 1305.077 | 78.1250 | 0.2469 | 1408.38 | 366.33 | 66 | 1.98455 |
| af9ec309 | 1305.067 | 78.1243 | 0.1949 | 1406.55 | 367.12 | 66 | 1.98466 |
| 76ede133 | 1284.055 | 76.8665 | 0.2396 | 1438.86 | 354.65 | 65 | 1.98435 |
| e5db5074 | 1306.107 | 78.1866 | 0.2127 | 1407.57 | 367.35 | 66 | 1.98319 |
| d84b500c | 1305.001 | 78.1204 | 0.3237 | 1405.74 | 367.08 | 66 | 1.98390 |
| 6ec48b6b | 1305.589 | 78.1556 | 0.2364 | 1407.57 | 367.19 | 66 | 1.98453 |
| bef62efb | 1305.656 | 78.1596 | 0.2993 | 1410.81 | 366.09 | 65 | 1.98392 |
| 85c3a1bd | 1306.655 | 78.2194 | 0.3735 | 1405.54 | 367.07 | 66 | 1.98451 |
| 216f226e | 1305.094 | 78.1260 | 0.2890 | 1406.35 | 367.24 | 66 | 1.98415 |

The warm-ups took 6.894080816 and 6.918567715 seconds.
The five measured calls of 4,194,304 units took
6.951031812, 6.930976841, 6.93420457, 6.942008004, 6.94503907 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.400, 1307.172,
1306.563, 1305.094 and 1304.525
TOPS. All 7182 audits passed.
The first warmup took 6.894 seconds.
The last three averaged 1305.394.

My isolated tests have medians
of 1305.067 on the square fourth
layer, 1305.001 in the opening,
and 1305.094 on the two narrow
third layer paths. The clocks
were within one MHz. The small
differences do not establish
a preference. None reached the
1307.403 median of PR 1198.
I restored the original schedule
and will keep the credit sequence
fixed for the transfer size test.
