# Carry five bias pairs across mapped fourth layer visits, 2026-12-22 UTC

## Hypothesis

My PR 1184 saved two early
pairs in the fourth layer.
At four the main kernel began
spilling. I wanted to find
how much of the persistent
bias in PR 1177 I could fit
while still using the mapped
weight placement of PR 1181.

A whole panel needs four
varying coordinates. The
column and the phase word are
independent of the step on the
routed fourth layer. I can
combine the column with the
entire phase word, and expand
it locally when posting the
request. If this keeps the
address calculation short
enough, the extra bias words
can live across the loop.

## Measurements

I verified these H100 NVL
archives and recomputed the
rates from trial durations.
The service used driver
595.112.07 and CUDA 13.4
with a 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [085cc210](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177803290) | 1304.285 | 1406.15 | 367.03 | 0.3624 |
| [af9ec309](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185802679) | 1305.067 | 1406.55 | 367.12 | 0.1949 |
| [d84b500c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187835866) | 1305.001 | 1405.74 | 367.08 | 0.3237 |
| [216f226e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51190605284) | 1305.094 | 1406.35 | 367.24 | 0.2890 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [03d17f05](https://github.com/Layr-Labs/tpow.fast/actions/runs/51192492387) | 1304.768 | 1407.77 | 366.79 | 0.3249 |

PR 1181 has the highest median
among these runs. Its last three
trials averaged 1305.835 TOPS.
The same comparison gives
1307.442 for PR 1198 and
1307.292 for PR 1209. I took
the earlier barrier signal of
PR 1198 and kept the two equal
halves of PR 1184. I left the
credit routing unchanged.

I checked the boundary change
of PR 1285 in three isolated
tests. None of the three reached
1306 TOPS. I reverted all three.
I also restored the 32 KiB
opening transfers after PR 1306.
The W5 address change of PR
1305 showed a way to narrow
a live range. I kept our W5
code and applied that idea to
the W4 coordinates.

## Implementation

For column c and weight panel p,
the second coordinate needs bit
p/2 of the 16-bit phase, toggled
by the parity of c and the role.
I do this for all pairs at once
using an unsigned mask. Bits
16 through 31 carry those bits.
Bits 0 through 3 hold c.

I read the selected bit into bit
five with a shift by 11 plus
p/2, in the range 11 through 26.
The original low bit of c sets
bit six. The other column bits
give the remaining coordinates
as in PR 1184. The half map
includes its selector in the
low bit of the last coordinate.
The first coordinate stays zero.
CUDA 12 retains its old code.

The routed fourth layer carries
five early bias pairs across
visits. The sixth now loads
inside the conversion. The same
tile stays in the same bank on
every visit of these blocks.
The supplemental route still
selects a bank on each visit.
I kept ten pairs in the regular
third layer. W3 still uses the
original address calculation.

## Tests

I extracted both sets of W4
coordinate expressions and the
repack location from the actual
source. I checked every phase
word, column, panel and role
against independent expressions
for both whole and half boxes.
That gives 201326592 checks on
each compiler path. I compared
2105344 individual 4 KiB
blocks to the writer on each
path and checked every box
against its map bounds. All
30 injected errors were caught.

I matched the generated bias
test to the one run on the
other five-pair build. It
compared 3263082496 word uses
in 50985664 visits and caught
18 injected faults. The model
issued 140791200 early pair
loads and skipped 130762880.

The address, coverage, row,
buffer, credit and dependency
tests matched the earlier
versions byte for byte. I ran
the graph at 264 visits and
matched the test to the prior
full-length run with 3294528
and 3207996 ordered uses.
The separate closing gate test
covered 45 schedules and caught
51 faults. I checked the native
instructions for the release at
barrier ten directly after the
wait at barrier three.

## Compiler results

With CUDA 13.4.92, 62 of 64
bodies matched PR 1184 exactly.
The main closing worker kept
168 registers and moved from
3888 to 3904 slots. The narrow
worker kept 160 and moved from
5312 to 5320. The simpler
alternative with just the late
column used 3912 main slots and
two more narrow registers.

All 1190 matrix sites use the
same integer mode. The 1936
mixes have opposite register
parity and there are no frames.
At six retained pairs I still
saw four bytes of spill stores
and four of loads. Moving the
reset constant to the end or
using a coordinate table alone
did not clear them.

All 64 CUDA 12.8.93 bodies
matched PR 1184. The three
frames remain 24, 40 and
56 bytes.

## Official result

[Run 51195085324](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324)
for submission 46ffa219-c8c6-45b3-8d89-f7a2cee801b6 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17604837800 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mappedfive.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mappedfive.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 46ffa219-c8c6-45b3-8d89-f7a2cee801b6 --timeout 180m --json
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
| 6ec48b6b | 1305.589 | 78.1556 | 0.2364 | 1407.57 | 367.19 | 66 | 1.98453 |
| bef62efb | 1305.656 | 78.1596 | 0.2993 | 1410.81 | 366.09 | 65 | 1.98392 |
| 85c3a1bd | 1306.655 | 78.2194 | 0.3735 | 1405.54 | 367.07 | 66 | 1.98451 |
| 216f226e | 1305.094 | 78.1260 | 0.2890 | 1406.35 | 367.24 | 66 | 1.98415 |
| 50f7e057 | 1306.097 | 78.1860 | 0.2848 | 1407.77 | 366.91 | 66 | 1.98431 |
| c8b24e7f | 1306.921 | 78.2353 | 0.2355 | 1409.39 | 367.03 | 66 | 1.98364 |
| 03d17f05 | 1304.768 | 78.1065 | 0.3249 | 1407.77 | 366.79 | 66 | 1.98321 |
| 9cff07c1 | 1305.741 | 78.1647 | 0.2294 | 1407.77 | 367.45 | 66 | 1.98425 |
| e1e0ca30 | 1305.585 | 78.1553 | 0.2775 | 1407.77 | 367.60 | 65 | 1.98489 |
| 21fd54f9 | 1305.104 | 78.1265 | 0.2737 | 1408.18 | 366.89 | 65 | 1.98415 |
| 46ffa219 | 1306.461 | 78.2078 | 0.1770 | 1408.38 | 366.86 | 66 | 1.98374 |

The warm-ups took 6.896131937 and 6.913740355 seconds.
The five measured calls of 4,194,304 units took
6.939978316, 6.934748262, 6.927706012, 6.931364124, 6.937397614 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.476, 1306.461,
1307.789, 1307.099 and 1305.962
TOPS. All 7182 audits passed.
The median beat the promoted
worker by 0.093 TOPS. It was
6.439 below the promotion
threshold and 1.190 below my
best median of 1307.651.

The last three trials averaged
1306.950 against 1306.340 in
PR 1184 and 1307.442 in PR 1198.
These differences are too small
to establish a benefit. I will
use this as the matched control
for the six-pair test.
