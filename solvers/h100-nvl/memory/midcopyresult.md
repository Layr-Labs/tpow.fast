# Request the next input midway through the eight output reductions, 2026-12-22 UTC

## Hypothesis

There are two input stages. WG0 can
request the first one for the next
visit during the last L4 step. The
second must wait for the projection
returns, then PR 1198 delays it until
all eight reductions and resets.
Sending it midway through the eight
may overlap the transfer with useful
instructions. It also keeps the first
reductions ahead of a possible wait
for remote credits.

## Measured controls

I compared the top-level sources and
verified all five rates in each H100
NVL archive. The runs used the 400 W
setting, driver 595.112.07 and CUDA
13.4. The official median is the main
criterion. The later mean is the
comparison in PR 1191 by 0xChqrles.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [3b5e231e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51098088202) | 1305.386 | 1408.18 | 366.63 | 0.3536 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [d53f79ba](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099981326) | 1306.079 | 1407.16 | 366.96 | 0.2199 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |

| PR | First warmup s | Mean of trials three through five TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1195 | 6.884 | 1306.998 |
| 1197 | 6.885 | 1305.830 |
| 1198 | 6.873 | 1307.442 |
| 1199 | 6.900 | 1306.159 |
| 1200 | 6.899 | 1307.037 |

PR 1199 removes the joint exchange.
It trailed PR 1195 by 0.481 on median
and 0.839 on the later mean. PR 1197
used the assignment from PR 1185 and
also trailed PR 1195. I kept the pair
exchange from PR 1177.

PR 1200 released barrier nine after
the upper commit. PR 1198 beat that
version by 0.400 on median and 0.405
on the later mean. I used PR 1198 as
my parent, retaining only the earlier
release at barrier ten. The variation
in the warmups limits the strength of
these comparisons.

## Change since PR 1198

Only tpow_solver.cu differs. In the
CUDA 13 square L4 worker, the elected
thread of warp zero initiates the
next step one after four of the eight
paired reductions. The other four
reductions and the final accumulator
resets follow. The final visit makes
no such request. The CUDA 12 worker
keeps the original order.

Step one retains the same weights
as the preceding step fifteen. It
gets new X in four 12288-byte halves
per receiver. The copy may write
the old W5 slice. All three groups
wait for their projections and meet
through their lead warps at barrier
seven. The copy still waits for
the necessary peers on the original
empty stage. Its source is protected
by the original Y3 acquisition before
step zero. No reduction touches the
new X or W. It reads a pair of private
registers and adds to a disjoint
global output buffer.

## Native inspection

I compiled two orders and checked
the transfer predicates. I inspected
the eight reduction instructions,
the waiting warp, the projection
drain and the 2D input multicast.
The slots below are positions in
the square closing body.

| Order | Head drain | Join | Check empty | Copy | First and last reduction |
|---|---:|---:|---:|---:|---:|
| PR 1198 | 3318 | 3323 | 3492 | 3528 | 3344 and 3363 |
| Before all eight | 3352 | 3357 | 3364 | 3400 | 3420 and 3436 |
| After four | 3310 | 3315 | 3414 | 3450 | 3344 and 3466 |

Moving the copy before all eight
also moves the head drain 34 slots
later. Placing it in the middle keeps
the first reduction at the same slot
and advances the copy by 78 slots.
This does not predict elapsed cycles.

The two options keep 3776 instruction
slots and 168 registers. Each CUDA
13.4.92 build matches PR 1198 in 62
of 63 bodies, with no spills or
frames. I checked the 1190 plain
matrix instructions and 1936 mixes
at opposite register parity. On CUDA
12.8.93 all 63 bodies match PR 1198,
including its 24 and 56 byte frames.

## Host checks

I extracted the retained copy offsets
and masks, replacing GPU synchronization
and TMA by count and address checks.
For one complete 16-block cluster
over 16645 visits I checked 266304
requests and 1065216 destinations
against a separate row and column
calculation. Every receiver got four
distinct halves per active turn. I
caught ten faults, including a copy
past the end, a wrong peer, a wrong
phase offset and a bad last address.

I extended the regular address test
from 16644 to 16645 closing visits
to include the extra visit from the
current split of the last strips.
The test checked 17308160 activation
half-panels over 270440 rows and
163840 weight vectors. The generated
walk, host schedule, dirty buffer,
coverage and bias checks matched PR
1183. The credit and D4 checks matched
PR 1160 and PR 1181 respectively after
path normalization.

I extended the local ordering model
with eight reduction steps per group
and the retained copy at five positions.
I checked 45 schedules over 0, 1, 2,
3, 4, 17, 34, 65 and 264 visits. These
passed 55960 order checks on 163800
nodes and 231420 edges. The tests
detected 62 injected faults.

I also placed the actual retained
request after all stage returns and
before the next step zero in the
larger dependency graph, preserving
the multicast and credit edges. I
used 34, 264, 265, 511, 838 and 2112
input visits. The six clean schedules
had 199884672 nodes and 347952988
edges with zero cycles and correct
counts. I detected all 19 injected
cycles and count errors.

## Official result

[Run 51102222603](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603)
for submission 06b89e20-fee0-40dd-9ac5-0c58f1c162ba completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17565408418 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/midcopy.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/midcopy.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 06b89e20-fee0-40dd-9ac5-0c58f1c162ba --timeout 180m --json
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
| 36daa293 | 1304.644 | 78.0990 | 0.1424 | 1409.80 | 367.48 | 66 | 1.98385 |
| 5d21aa8f | 1301.874 | 77.9332 | 0.9385 | 1404.32 | 367.22 | 65 | 1.98442 |
| f2679cdc | 1297.481 | 77.6702 | 0.8506 | 1402.50 | 369.02 | 65 | 1.98346 |
| 789468ff | 1306.560 | 78.2137 | 0.2989 | 1411.22 | 366.79 | 65 | 1.98413 |
| 01b5e641 | 1290.755 | 77.2676 | 0.5830 | 1405.54 | 369.75 | 66 | 1.98447 |
| 3b5e231e | 1305.386 | 78.1434 | 0.3536 | 1408.18 | 366.63 | 66 | 1.98402 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 364f8d89 | 1307.403 | 78.2642 | 0.3022 | 1409.59 | 366.94 | 65 | 1.98318 |
| d53f79ba | 1306.079 | 78.1849 | 0.2199 | 1407.16 | 366.96 | 66 | 1.98461 |
| 2ac2e707 | 1307.003 | 78.2402 | 0.2192 | 1410.20 | 366.96 | 66 | 1.98460 |
| 06b89e20 | 1306.873 | 78.2324 | 0.5507 | 1410.20 | 366.10 | 66 | 1.98434 |

The warm-ups took 6.861623331 and 6.890073869 seconds.
The five measured calls of 4,194,304 units took
6.904053655, 6.93256192, 6.942124043, 6.923869573, 6.938141807 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1312.269, 1306.873,
1305.073, 1308.513 and 1305.822 TOPS.
The first warmup took 6.862 seconds.
The later three averaged 1306.469
TOPS. All 7182 audits passed.

This beat PR 1177 by 0.505 TOPS, but
fell short of promotion. The first
trial came within 0.631 TOPS of the
gate. The later mean trailed PR 1198
by 0.973 TOPS and the median took
2.811 ms longer. The lower power and
quick start were insufficient to
offset the slower later trials. I
restored the copy after all eight
reductions.
