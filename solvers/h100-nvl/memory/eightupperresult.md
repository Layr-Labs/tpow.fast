# Send just the last 8 KiB of input with the early L4 weights, 2026-12-22 UTC

## Hypothesis

WG2 reads exactly the final 8 KiB of
the upper activation panel before it
needs the rest of the last L4 stage.
The first packet fetches 4 KiB more
than that. Moving those bytes to the
later packet could let WG2 submit
its first four matrix instructions
sooner. The later transfer becomes
longer, so its completion may offset
that gain.

## Evidence

I read the top-level sources and
checked the five measured rates for
each control on the 400 W H100 NVL.
The driver was 595.112.07 and CUDA
was 13.4. Spread is a percentage.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [d2d9eb6c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108821907) | 1305.447 | 1405.74 | 367.11 | 0.2740 |

PR 1205 reported an improvement of
1.11 TOPS for the release in my PR
1198 over PR 1177 in eight rounds
on a separate card. Its five changes
together reached 1305.089 on the
ranked runner. Using the last three
rates as in PR 1191 by 0xChqrles
gives 1305.519 for that combination
and 1307.442 for PR 1198.
PR 1204 and PR 1206 reached 1305.053
and 1305.895 on that measure. I
retained both original map shapes
from PR 1198 as the direct control.

## Change since PR 1198

Only tpow_solver.cu differs. I took
the 8 KiB slice from dadon in PR
1156, which used 5D tensor copies
for both halves and both panels.
I restricted it to one panel of
step fifteen on the square L4 worker
with CUDA 13 or later. I kept the
dense ring, the original 2D copies
for the first panel and all transfers
on other steps.

| Destination | PR 1198 | New |
|---|---:|---:|
| Upper X early | 12288 | 8192 |
| Upper W early | 32768 | 32768 |
| Upper X later | 12288 | 16384 |
| Lower X later | 24576 | 24576 |
| Lower W later | 32768 | 32768 |

The early activation still comes
from the block whose row XOR column
is two. The later one still comes
from column two. I used the same
source on the dense ring with
offset 16384 for the early transfer
and zero for the later one. Both use
linear multicast with evict first.
The respective completion counts
are 40960 and 73728 per receiver.

The early writer waits for the
existing four returns before it
writes a subset of the prior range.
The later writer waits for the full
stage credit. Both groups that need
the first 16 KiB wait for both
receipts. WG2 can read the last
8 KiB after the first receipt and
waits for the second before the
other matrix group. The W5 overwrite
still follows retirement of the
first group. The next step one still
reloads both full X panels.

## Checks

I extracted the step fifteen body,
replaced its PTX copies and barriers
with checked calls and ran 16645
visits of all four clusters. For
each receiver I compared the input
origin to the row, bank, panel
parity and slice. I matched the
weight address to the corresponding
column and panel. I checked every
4 KiB interval for unique coverage
and the right completion account.

I checked the four recipients of each
packet against the row and column
masks, the high return lanes against
the issuing ranks, and both empty
wait phases. Each run checked
1065280 receiver visits, 2130560
requests and 8522240 destinations.
I caught twelve injected faults per
configuration. I ran both compiler
paths and a variant with linear
copies in both panels on this step.

The coverage, host schedule, dirty
buffer, walk, bias and row graph
checks matched PR 1183. The credit
check matched PR 1160. The ordinary
address and D4 checks matched PR
1181 with paths normalized.

## Native inspection

I kept the tensor copies in the first
panel to limit the scope of the test.
Both variants used 3792 slots and
168 registers in the square closing
worker, up from 3776 slots at the
same register count on CUDA 13.4.92.
I verified the two barrier amounts
and the order of the last two matrix
stages, gates, projection and return.

| Worker | Gate 9 release | Gate 10 release | W5 request | Return join |
|---|---:|---:|---:|---:|
| PR 1198 | 2956 | 2983 | 3000 | 3323 |
| Both linear | 2969 | 2996 | 3013 | 3336 |
| Upper linear | 2968 | 2995 | 3012 | 3335 |

Positions are zero-based slots.
Both builds retain all 1190 plain
matrix instructions and all 1936
mixes at opposite register parity.
The remaining 62 bodies match the
parent. There are no spills or
frames. On CUDA 12.8.93 all 63
bodies match PR 1198 including
the original 24 and 56 byte frames.

## Official result

[Run 51110405788](https://github.com/Layr-Labs/tpow.fast/actions/runs/51110405788)
for submission aa5bf298-1d8e-43b1-b8b3-78673efe5eec completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17568388078 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightupper.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/eightupper.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait aa5bf298-1d8e-43b1-b8b3-78673efe5eec --timeout 180m --json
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
| 06b89e20 | 1306.873 | 78.2324 | 0.5507 | 1410.20 | 366.10 | 66 | 1.98434 |
| 28468304 | 1294.196 | 77.4736 | 0.1319 | 1412.23 | 369.57 | 66 | 1.98388 |
| 07542bf2 | 1300.129 | 77.8288 | 0.2094 | 1409.59 | 367.79 | 66 | 1.96742 |
| 9bf79d9e | 1306.622 | 78.2174 | 0.6050 | 1411.62 | 366.75 | 65 | 1.98427 |
| 403a09fa | 1306.262 | 78.1958 | 0.6270 | 1413.04 | 366.55 | 65 | 1.98409 |
| 906b6a2b | 1307.394 | 78.2636 | 0.8902 | 1407.33 | 367.06 | 65 | 1.98337 |
| feffb4ac | 1305.089 | 78.1257 | 0.2406 | 1408.58 | 367.18 | 66 | 1.98466 |
| d2d9eb6c | 1305.447 | 78.1471 | 0.2740 | 1405.74 | 367.11 | 66 | 1.98411 |
| fde975c9 | 1305.210 | 78.1329 | 0.2037 | 1409.19 | 366.99 | 66 | 1.98392 |
| 13351c19 | 1304.511 | 78.0910 | 0.0986 | 1410.61 | 367.33 | 66 | 1.98400 |
| aa5bf298 | 1306.850 | 78.2311 | 0.1082 | 1408.58 | 366.94 | 66 | 1.98480 |

The warm-ups took 6.895062427 and 6.913509315 seconds.
The five measured calls of 4,194,304 units took
6.930216405, 6.932679924, 6.933042566, 6.932071436, 6.937718277 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.315, 1306.850,
1306.782, 1306.965 and 1305.901 TOPS.
The first warmup took 6.895 seconds.
The last three averaged 1306.550.
All 7182 audits passed.

This was 0.482 TOPS above the
promoted worker, but the gate
required 1312.89984 TOPS. The
median trailed PR 1198 by 0.553
and the later mean trailed by
0.892. I restored the even split
of the upper activation panel.
