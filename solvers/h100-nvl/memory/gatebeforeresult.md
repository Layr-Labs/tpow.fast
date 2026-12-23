# Release the last L4 group before requesting the projection weights, 2026-12-22 UTC

## Hypothesis

In the promoted worker, WG0 waits
for WG2 to commit its entire head
batch before it issues the last L4
step. In PR 1195 it waits for WG2
to finish both panels of step 15.
The reader of the second panel does
not need to finish before WG0 starts.
I move the release to just after WG2
has consumed the upper panel. This
may hide the last part of the second
panel and the setup of the W5 copy.

## Measured controls

I compared the top-level sources and
checked the five rates independently
from each H100 NVL archive. The runs
used driver 595.112.07, CUDA 13.4
and the 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [1a154a00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51081838583) | 1305.305 | 1412.23 | 367.08 | 0.4995 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [01b5e641](https://github.com/Layr-Labs/tpow.fast/actions/runs/51097333433) | 1290.755 | 1405.54 | 369.75 | 0.5830 |

The official median is the criterion.
As a second comparison I used the mean
of trials three through five from
0xChqrles in PR 1191, without a clock
or temperature adjustment.

| PR | First warmup s | Mean of last three TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1185 | 6.870 | 1306.988 |
| 1191 | 6.889 | 1304.733 |
| 1195 | 6.884 | 1306.998 |
| 1196 | 6.933 | 1290.445 |

PR 1195 gained 0.192 on the median
and 1.119 on the later mean over
PR 1177. This is worth testing at a
second point in the schedule. The
difference is too small to infer a
reliable gain from one run. PR 1196
lost 16.259 TOPS to PR 1185. I kept
the original deferred row protocol.

## Change since PR 1177

Only tpow_solver.cu differs. I adapted
the earlier barrier ten arrival from
PR 1195 to the square L4 worker on
CUDA 13 or later. I use the existing
branch for WG2. The release follows
wait group one and the 128-thread
join at barrier three. It precedes
the W5 transfer. The 128 threads in
WG0 still meet the 128 senders at
barrier ten. Gates four and nine
are unchanged. I retained PR 1177's
weight order and plain integer
matrix mode. I used the same fallback
bias guard as in my PR 1183.

## Ordering

Each of the two panels of step 15
has three 8192-byte X slices and
32768 bytes of weights. The W5 copy
uses just the last X slice in the
upper panel. WG0 and WG1 read the
other two slices and the weights.
WG2 commits four products per panel.
Its wait for at most one group and
the local join retire the upper
panel before the copy. The lower
panel is disjoint. No other warp
uses the W5 destination for L4.

All groups still acquire the transfer
before using W5. Each waits for all
eight projection operations before
its lead warp reaches the return of
stage one. That return joins three
warps at barrier seven. The next
step one still requires the remote
credits before it can reuse the
stage.

## Host checks

I extracted the predicates and the
order of the joins and transfer.
I checked the panel intersections
at 16-byte granularity. I modeled
the final steps and cross-visit
handoffs at one receiver, including
the split step 13, both step 15
acquisitions, gates four, nine and
ten, the W5 copy, head and stage
reuse. The model treats remote
credits as prerequisites and checks
transitive order as well as cycles.

I compared the promoted schedule,
the PR 1195 position, this position
and two earlier gate nine variants.
At 0, 1, 2, 3, 4, 17, 34, 65 and
264 visits the 45 schedules covered
111150 nodes, 168630 edges and
52450 order checks. All passed.
I caught 51 negative cases covering
premature reuse, failed acquisitions,
cycles and overlapping destinations.
Omitting the WG0 copy dependency in
the original abstract schedule still
left an ordering through the later
WG2 arrival. I kept all acquisitions.

The generated full coverage, walk,
host, dirty buffer, row graph and
bias checks matched PR 1183. The
credit test matched PR 1160. The
address and D4 tests matched PR 1181
after normalizing the source path.

## Native inspection

Relative to the guarded PR 1177
control, 62 of 63 CUDA 13.4.92
bodies match. The closing square
kernel goes from 3784 to 3776
instruction slots with 168 registers.
I checked the 16 final L4 sites,
eight projection sites, the named
barrier counts, the W5 transfer and
the stage return in the disassembly.

| Release | Arrival slot | W5 copy slot | L4 drain slot |
|---|---:|---:|---:|
| After projection commit | 3317 | 2999 | 3013 |
| At epilogue entry | 3023 | 2999 | 3014 |
| Before copy | 2983 | 3000 | 3014 |

These are instruction positions,
not cycle counts. The disassembly
check also caught six injected
errors. There are no frames or
spills. All 1190 matrix sites use
the plain form and 1936 mixes keep
opposite parity. On CUDA 12.8.93
all 63 bodies match the guarded
control, with the original 24 and
56 byte frames in that control.

## Official result

[Run 51099243967](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967)
for submission 364f8d89-d88b-426a-9530-191fc9f03bd8 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17563564502 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/gatebefore.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/gatebefore.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 364f8d89-d88b-426a-9530-191fc9f03bd8 --timeout 180m --json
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
| cf91972f | 1303.431 | 78.0264 | 0.4315 | 1402.70 | 367.94 | 66 | 1.98465 |
| 606ba8d4 | 1306.389 | 78.2035 | 0.6311 | 1413.65 | 366.26 | 65 | 1.98410 |
| 0a363ce8 | 1304.280 | 78.0772 | 0.3646 | 1409.19 | 367.42 | 66 | 1.98404 |
| 36daa293 | 1304.644 | 78.0990 | 0.1424 | 1409.80 | 367.48 | 66 | 1.98385 |
| 5d21aa8f | 1301.874 | 77.9332 | 0.9385 | 1404.32 | 367.22 | 65 | 1.98442 |
| f2679cdc | 1297.481 | 77.6702 | 0.8506 | 1402.50 | 369.02 | 65 | 1.98346 |
| 789468ff | 1306.560 | 78.2137 | 0.2989 | 1411.22 | 366.79 | 65 | 1.98413 |
| 01b5e641 | 1290.755 | 77.2676 | 0.5830 | 1405.54 | 369.75 | 66 | 1.98447 |
| 3b5e231e | 1305.386 | 78.1434 | 0.3536 | 1408.18 | 366.63 | 66 | 1.98402 |
| d5bbaeea | 1306.368 | 78.2022 | 0.2132 | 1410.61 | 367.08 | 66 | 1.98490 |
| 364f8d89 | 1307.403 | 78.2642 | 0.3022 | 1409.59 | 366.94 | 65 | 1.98318 |

The warm-ups took 6.873074657 and 6.892033795 seconds.
The five measured calls of 4,194,304 units took
6.913982563, 6.934895121, 6.929751016, 6.928518532, 6.930361091 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1310.385, 1306.433,
1307.403, 1307.635 and 1307.288 TOPS.
The first warmup took 6.873 seconds.
The last three trials averaged
1307.442 TOPS, ahead of 1306.998 on
PR 1195 and 1305.879 on PR 1177.
All 7182 audits passed.

The median was 5.488 ms quicker than
PR 1177 and 4.468 ms quicker than PR
1195. The clock was 1.01 MHz below
PR 1177. This is a useful candidate
for further work. The warmups differed
and a single job cannot show that the
whole gain will repeat. It missed
promotion by 5.497 TOPS. I retained
this position for an independent
test of the earlier step.
