# Broadcast eight accumulator groups during each square hidden conversion, 2026-12-22 UTC

## Hypothesis

Each hidden conversion initializes
128 accumulators per lane for the
next visit. In the first three square
layers CUDA 13 merges the repeated
shared loads into one. This leaves
many scalar moves on the conversion
path. I want fewer scalar moves while
preserving overlap with the bias
loads and packing. Using the shared
path for every reset risks contention
with bias and matrix traffic.

## Controls

I checked the top-level sources and
the five rates from the H100 NVL run
archives. The runs used the 400 W
setting, driver 595.112.07 and CUDA
13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [28468304](https://github.com/Layr-Labs/tpow.fast/actions/runs/51028564932) | 1294.196 | 1412.23 | 369.57 | 0.1319 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [06b89e20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603) | 1306.873 | 1410.20 | 366.10 | 0.5507 |

PR 1110 by dadon used 32 distinct
vector loads on the first three
layers, along with several other
changes. I checked the volatile PTX
and the loop. Its score cannot tell
us what the loads alone cost. Here
I use only eight distinct loads on
the square path while retaining
register moves on the other groups.

PR 1198 is my direct control. Its
last three trials averaged 1307.442
TOPS, compared with 1307.037 in PR
1200 and 1306.469 in PR 1201, using
the comparison from 0xChqrles in PR
1191. PR 1201's first trial reached
1312.269 but its official median
trailed PR 1198 by 0.530. I restored
the request after all eight reductions
and kept the earlier release at
barrier ten.

## Change since PR 1198

Only tpow_solver.cu differs. In the
CUDA 13 square opening and square
L3 conversions I split the 128 reset
words into eight groups of sixteen.
The first four in each group come
from a single shared load. The other
twelve come from the original pairs
of scalar moves. All words receive
the same accumulator offset. The
addresses of the input, bias and output
remain fixed. L4 retains its separate
projection and reset schedule.

One thread initializes four equal
words at shared offset 0x38850 before
the cluster join. The vector follows
both head barriers and ends exactly
at the end of the allocation. It is
16-byte aligned, immutable during
the loop and broadcast to all lanes.
The volatile qualifier keeps these
loads separate. It does not substitute
for the initial synchronization.

## Native inspection

I compiled two ordinary variants
using the first or third group of
four in each sixteen. Neither changed
the number of vector loads or the
body lengths. I then compared four
and eight actual loads. I counted
only the 128-bit shared loads at
offset 0x38850 and checked the store
that initializes it. The opening
body includes both L1 and L2.

| Policy | Opening loads | Closing loads | Opening slots | Closing slots |
|---|---:|---:|---:|---:|
| PR 1198 | 2 | 1 | 4664 | 3776 |
| First ordinary | 2 | 1 | 4664 | 3776 |
| Third ordinary | 2 | 1 | 4664 | 3776 |
| Four distinct | 8 | 4 | 4648 | 3768 |
| Eight distinct | 16 | 8 | 4624 | 3760 |

The submitted version removes 56
instruction slots. Its two changed
bodies retain 164 and 168 registers
on CUDA 13.4.92. Each still has 64
64-bit shared load sites and 256
multiplier sites. The opening has
16 activation stores and the closing
has eight. All 1190 matrix sites use
the plain form. All 1936 mixes retain
opposite register parity. There are
no spills or frames. The other 61
bodies match. On CUDA 12.8.93 all
63 match PR 1198, including its 24
and 56 byte frames.

## Host verification

I extracted the conversion, packing
and reset loops. I substituted counted
assignments for the shared PTX and
register moves after checking the
four destination expressions and
load address. I compared the result
against separate scalar indexing and
a widened product followed by the
required 32-bit wrap. I required one
assignment per word and the correct
reset source at each index.

I tested 384 thread positions, 128
patterns and six configurations for
each of three versions. The patterns
include alternating endpoints, ordered
bytes, accumulator bounds and random
words. Each version made 294912 calls,
checked 37748736 packed bytes and
37748736 reset words and detected
ten injected faults. In the submitted
version those six configurations
used 12582912 shared and 25165824
register assignments in aggregate.

I checked the vector address in the
two real initialization paths. The
bias selection and lifetime model
matched PR 1183. The coverage, walk,
host schedule, dirty buffer and row
graph tests matched PR 1183. The
credit test matched PR 1160 and the
address and D4 tests matched PR 1181
after path normalization.

## Official result

[Run 51103599277](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277)
for submission 9bf79d9e-673b-4493-a245-bb8a9c8159d4 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17566157226 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightloads.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightloads.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9bf79d9e-673b-4493-a245-bb8a9c8159d4 --timeout 180m --json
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
| 789468ff | 1306.560 | 78.2137 | 0.2989 | 1411.22 | 366.79 | 65 | 1.98413 |
| 01b5e641 | 1290.755 | 77.2676 | 0.5830 | 1405.54 | 369.75 | 66 | 1.98447 |
| 3b5e231e | 1305.386 | 78.1434 | 0.3536 | 1408.18 | 366.63 | 66 | 1.98402 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 364f8d89 | 1307.403 | 78.2642 | 0.3022 | 1409.59 | 366.94 | 65 | 1.98318 |
| d53f79ba | 1306.079 | 78.1849 | 0.2199 | 1407.16 | 366.96 | 66 | 1.98461 |
| 2ac2e707 | 1307.003 | 78.2402 | 0.2192 | 1410.20 | 366.96 | 66 | 1.98460 |
| 06b89e20 | 1306.873 | 78.2324 | 0.5507 | 1410.20 | 366.10 | 66 | 1.98434 |
| 28468304 | 1294.196 | 77.4736 | 0.1319 | 1412.23 | 369.57 | 66 | 1.98388 |
| 07542bf2 | 1300.129 | 77.8288 | 0.2094 | 1409.59 | 367.79 | 66 | 1.96742 |
| 9bf79d9e | 1306.622 | 78.2174 | 0.6050 | 1411.62 | 366.75 | 65 | 1.98427 |

The warm-ups took 6.865346505 and 6.891465403 seconds.
The five measured calls of 4,194,304 units took
6.907774391, 6.935505324, 6.94966308, 6.930222195, 6.933893019 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1311.562, 1306.318,
1303.657, 1307.314 and 1306.622 TOPS.
The first warmup took 6.865 seconds.
The later three averaged 1305.864
TOPS. All 7182 audits passed.

This trailed PR 1198 by 0.781 TOPS
on official median and 1.578 on the
later mean. The median time increased
by 4.142 ms despite 56 fewer slots
and a 2.03 MHz higher clock. I
restored the original reset patterns
in the first three layers. The fourth
layer has a distinct interval between
the projection commit and drain in
which to test the vector form.
