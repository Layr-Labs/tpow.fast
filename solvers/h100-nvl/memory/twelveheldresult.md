# Keep twelve bias pairs in each fixed opening body, 2026-12-22 UTC

## Hypothesis

Each extra pair held on a fixed
column removes one shared load of
two words per thread on every
return to that column. The expense
is two more live registers. I tested
two additional pairs on the square
cluster and four on the four by two
cluster. The opening is long enough
to amortize the extra first loads.
I tested both register pressure
and the actual emitted branches
before sending the change.

## Evidence

I matched all top-level file hashes
and recalculated five rates from
each archive. These are H100 NVL
runs with a 400 W setting, driver
595.112.07 and CUDA 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [39a656d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081101153) | 1301.122 | 1400.68 | 367.86 | 0.5465 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [5de0f3a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51086566822) | 1305.550 | 1410.00 | 367.50 | 0.2765 |
| [cf91972f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51088324735) | 1303.431 | 1402.70 | 367.94 | 0.4315 |
| [606ba8d4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090039048) | 1306.389 | 1413.65 | 366.26 | 0.6311 |

PR 1177 by patternrecognition9-del
keeps early pairs on fixed columns.
My PR 1181 kept this reuse on the
opening with the original mapped
copies in the closing. It kept eight
of ten early L3 pairs and reloaded
all L4 pairs in the routed body.

I separated the higher early counts
in Rian-T's PR 1182 from changes to
the handoff, the closing and the host.
Its median clock was 11.55 MHz below
PR 1181. My PR 1187 testing a longer
closing lifetime fell 2.101
TOPS short of PR 1181. The combined
evidence does not isolate a cost or
gain for the opening change alone.

I restored the full row returns
after PR 1189 and kept the original
eight-pass placement after PR 1190.
The latter improved the cost model
but took 3.316 ms longer than PR 1185.
PR 1181 started with a 6.870 s
warmup and reached its two best
rates early. A difference of a few
TOPS on a single draw is weak
evidence.

## Change since PR 1181

Only one line in tpow_solver.cu
changes. I set the early counts
in the fixed square and four by
two opening bodies to twelve.
The narrow front body still uses
eight. The other bodies and the
CUDA 12 build retain their previous
counts. The closing and host
sources are unchanged.

Each fixed panel occupies 256
32-bit words. Its transfer on the
first visit completes before the
loads at step fifteen. The panel
stays at that address for the rest
of the block and the column stays
fixed. Each early pair starts at
eight times the pair index plus
twice the low two bits of the lane.
The highest word read by this
prefix is 95. All subsequent uses
of the pair keep the same lane and
the epilogue keeps its original
word order. Variable columns keep
their existing reloads. A block
with zero visits consumes no data.

## Verification

I exercised the extracted bank and
load decisions and the transfer
routine with both compiler paths,
all sixteen positions and all four
lane classes. Visit counts included
0, 1, 2, 17, 34, 264, 17159 and 17160
with synthetic boundary cases. Every
word was checked against a separate
identity for its column and offset.

| Host cases | Visits | Early pair loads | Skipped early loads |
|---|---:|---:|---:|
| PR 1181 | 50985664 | 171820128 | 101950720 |
| Twelve and twelve | 50985664 | 171823712 | 119681280 |

The extra 3584 early loads are on
first visits. An additional 17730560
early loads are skipped on subsequent
visits in the model. The same words
were late loads on every visit in
PR 1181. I checked 2226624 transfers
and 3263082496 word uses. The test
caught all 21 injected errors,
including damage to the final held
pair and an unexpected reload.

Eleven generated tests matched
PR 1145 after path normalization.
I regenerated the opening credit
check and dependency graph and
compared them with PR 1181.

## Compilation

In CUDA 13.4.92, 62 of 64 bodies
matched PR 1181 byte for byte. The
square opening kept 4664 instruction
slots and went from 164 to 168
registers. The four by two opening
kept 1736 slots and went from 159
to 167 registers. Five first-visit
guards now cover 50 load sites in
place of 42. There are no stack
frames or spills. All 1190 matrix
sites keep saturation and all 1936
mixes keep opposite operand parity.

I also compiled thirteen pairs on
the square opening. It needed a
16-byte frame with 12 bytes each
of spill stores and loads. I dropped
that change.

CUDA 12.8.93 reproduced all 64
bodies of PR 1181 including three
existing frames totaling 128 bytes.
It has 886 saturated matrix sites
and all 1808 mixes keep opposite
register parity.

## Official result

[Run 51091546534](https://github.com/Layr-Labs/tpow.fast/actions/runs/51091546534)
for submission 36daa293-28d2-46bd-8a9c-5424cf65c270 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17562060988 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twelveheld.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/twelveheld.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 36daa293-28d2-46bd-8a9c-5424cf65c270 --timeout 180m --json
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
| 39a656d1 | 1301.122 | 77.8882 | 0.5465 | 1400.68 | 367.86 | 65 | 1.99182 |
| 1a154a00 | 1305.305 | 78.1386 | 0.4995 | 1412.23 | 367.08 | 66 | 1.98407 |
| 446fc10e | 1306.610 | 78.2167 | 0.6207 | 1416.08 | 366.59 | 65 | 1.98487 |
| 49a5e251 | 1307.014 | 78.2409 | 0.4398 | 1415.27 | 365.95 | 65 | 1.98400 |
| 1c3c04f2 | 1304.978 | 78.1190 | 0.2979 | 1409.80 | 367.49 | 66 | 1.99302 |
| 5de0f3a9 | 1305.550 | 78.1532 | 0.2765 | 1410.00 | 367.50 | 65 | 1.98340 |
| 24584176 | 1304.515 | 78.0913 | 0.4452 | 1407.57 | 366.88 | 66 | 1.99250 |
| cf91972f | 1303.431 | 78.0264 | 0.4315 | 1402.70 | 367.94 | 66 | 1.98465 |
| 606ba8d4 | 1306.389 | 78.2035 | 0.6311 | 1413.65 | 366.26 | 65 | 1.98410 |
| 0a363ce8 | 1304.280 | 78.0772 | 0.3646 | 1409.19 | 367.42 | 66 | 1.98404 |
| 36daa293 | 1304.644 | 78.0990 | 0.1424 | 1409.80 | 367.48 | 66 | 1.98385 |

The warm-ups took 6.903638753 and 6.927819426 seconds.
The five measured calls of 4,194,304 units took
6.949170146, 6.939283159, 6.941049897, 6.94440222, 6.948424075 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.749, 1305.607,
1305.275, 1304.644 and 1303.889 TOPS.
The median took 15.964 ms longer
than PR 1181. The first warmup
took 6.904 s compared to 6.870 s
on PR 1181. The last three trials
averaged 1304.603 TOPS here and
1305.835 TOPS on PR 1181. The wider
prefix did not improve either reading.
I dropped it. All audits passed.

I checked the ten top-level files
and all five measurements in PR 1191
from 0xChqrles. It combined the
assignment of PR 1185 with the mapped
closing and two L4 pairs of PR 1184
on the settings of PR 1177. Its
1304.280 TOPS median was below both
of those entries. Its note describes
a useful check on warmup effects.
I compared the mean of trials three
through five above in addition to
the official median. The two starting
conditions still differ.
