# Move a sixth four-row strip to the regular closing workers, 2026-12-22 UTC

## Hypothesis

I am testing the end of the
closing layer pair. Each regular
block works on the same columns
throughout a launch. The two
supplemental pairs visit all
sixteen columns. Their bias and
weight traffic and their timing
can differ from the regular path.

PR 1177 shifted a fifth four-row
strip from those pairs to the
regular workers on a full launch.
I shift a sixth. The regular
workers each gain one visit.
Each supplemental worker loses
32. At an assumed 40 microseconds
per visit, the regular route would
take 40 microseconds longer and
the supplemental route could
finish up to 1.28 ms earlier.
Only a delay exposed at the
end of the launch can be saved.
The official trials supply wall
time and no per-route counters.

## Timing controls

I compared the top-level sources
and verified the five trial rates
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [af33b618](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078029297) | 1305.989 | 1410.61 | 366.91 | 0.1883 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [99b34878](https://github.com/Layr-Labs/tpow.fast/actions/runs/51126575775) | 1305.086 | 1407.77 | 367.18 | 0.5638 |
| [e33c9a5d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51130156463) | 1302.684 | 1409.19 | 367.88 | 0.1970 |

PR 1179 retained five moved
strips. My PR 1181 used four,
with other changes including
mapped closing weights. Its
1307.651 median exceeded the
1307.403 of PR 1198 which used
five. I retained the latter as
the parent. Its last three trials
averaged 1307.442 against 1305.835
for PR 1181. The narrow workers of
PR 1222 and the projection starts
of PR 1226 yielded 1305.074 and
1302.532 on those trials. I kept
the original wait sequence and
scalar starts of PR 1198 here.

## Exact work assignment

Only tpow_solver.cu differs.
TPOW_PIPE_MOVED_ADD changes from
one to two. At a bundle size of
65 grids the old total was five
and the new one is six.

For T visits the number of
supplemental packets is now
floor(257 T / 8580). This is
the reduced ratio for 514 packets
in 17160 visits. Write P for
that integer. Regular blocks
take T minus P visits, four rows
per visit. The pairs take 32 P
visits with eight visits per row.
The latter start at row 4(T-P)
and end before 4T. The same split
is used for L3 and L4. The number
of output units is 48 T before
trimming the partial last visit.

| Full launch | Parent | Candidate |
|---|---:|---:|
| Regular visits | 16645 | 16646 |
| Supplemental packets | 515 | 514 |
| Supplemental visits | 16480 | 16448 |
| First supplemental row | 66580 | 66584 |
| End row, exclusive | 68640 | 68640 |

This is a general change in the
work distribution. The assignment
differs at 8582 of the 17160
positive visit counts. The first
difference is at T equal to 100.
It differs at 35 of the 65 full
grid boundaries. The threshold
for a nonempty supplemental packet
remains 34 visits.

## Verification

I regenerated the host coverage
and traversal checks using the
actual split. I checked the reduced
fraction independently and the
equivalent whole-grid rule, eight
packets per grid less the ceiling
of six times the grid count divided
by 65. I tested all 823680 positive
bundle sizes, covering 17127 online
visit counts and 1584 smaller
conventional cases. Maximum padding
is 47 units. The coverage test
caught eleven injected faults.

The address walk checked 52730816
hidden and projection destinations,
1687386112 panel reads and all
823680 deferred outputs of a
full launch. It detected ten
injected faults. The dirty buffer
and schedule test covered 1290813
calls and 8142980 batches, with
445564 replays and thirteen detected
faults. Bias, address, credit and
D4 tests matched the control after
path normalization.

I checked the event graph for
34, 37, 263, 264, 265, 528, 1056,
1320, 2112 and 17160 visits.
Thirty negative checks stress
missing or reordered dependencies
and cycles. At full size the
opening graph ordered 873238080
events and the closing graph
ordered 845092352. The latter
had 1481584090 dependencies and
3208164 checked reuse orders.
Neither graph had a cycle or
mismatched credits.

## Native inspection

I also built a seven-strip variant
on CUDA 13.4.92. Both variants
match all 63 device bodies in
PR 1198 byte for byte, with
1190 plain matrix instructions
and all 1936 mixes at opposite
parity. There are no frames or
spills. I chose the smaller
change first. It moves only one
packet at full size and retains
the original launch geometry.

On CUDA 12.8.93, all 63 bodies
match PR 1198 including the same
24 byte opening frame and 56
byte closing frame.

## Official result

[Run 51131665367](https://github.com/Layr-Labs/tpow.fast/actions/runs/51131665367)
for submission 7c3f4bd5-2fc5-4231-b575-6f801a02ccb1 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17579410720 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sixstrips.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sixstrips.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 7c3f4bd5-2fc5-4231-b575-6f801a02ccb1 --timeout 180m --json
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
| a40a5759 | 1306.103 | 78.1864 | 0.8331 | 1409.80 | 366.66 | 66 | 1.98338 |
| 4f5bf23c | 1296.917 | 77.6365 | 0.5813 | 1408.38 | 368.99 | 66 | 1.98386 |
| 2a55b437 | 1305.618 | 78.1573 | 0.2875 | 1408.18 | 367.30 | 66 | 1.98458 |
| c233fbbd | 1298.834 | 77.7512 | 0.5952 | 1406.15 | 368.69 | 66 | 1.98454 |
| 99b34878 | 1305.086 | 78.1255 | 0.5638 | 1407.77 | 367.18 | 66 | 1.98383 |
| 81ce870d | 1302.347 | 77.9615 | 0.6333 | 1409.80 | 367.32 | 65 | 1.95537 |
| fb31a02f | 1305.409 | 78.1448 | 0.2631 | 1407.16 | 367.16 | 66 | 1.98440 |
| 20666c5e | 1305.704 | 78.1625 | 0.2020 | 1408.99 | 367.14 | 66 | 1.98463 |
| e33c9a5d | 1302.684 | 77.9817 | 0.1970 | 1409.19 | 367.88 | 66 | 1.98487 |
| 6f3c7459 | 1305.695 | 78.1619 | 0.3245 | 1406.35 | 367.32 | 66 | 1.98411 |
| 7c3f4bd5 | 1305.830 | 78.1700 | 0.3835 | 1406.15 | 367.05 | 66 | 1.98469 |

The warm-ups took 6.888061102 and 6.916370397 seconds.
The five measured calls of 4,194,304 units took
6.923998123, 6.950602973, 6.938095515, 6.936887785, 6.942318812 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1308.489, 1303.481,
1305.830, 1306.058 and 1305.036 TOPS.
All 7182 audits passed and the
first warmup took 6.888 seconds.

The median trailed PR 1198 by
1.573 TOPS at 3.44 MHz less.
The last three averaged 1305.641.
These measurements give no evidence
of a benefit from shifting a sixth
strip. I kept five and set aside
the seven-strip variant.
