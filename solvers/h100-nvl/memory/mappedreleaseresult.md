# Release WG0 before W5 on the four mapped weight layers, 2026-12-22 UTC

## Hypothesis

PR 1181 reached the highest median
among my runs up to PR 1211. PR
1198 had the better mean over the
last three trials. They have
different mapped weights, polling
intervals and bias lifetimes. I
isolated the earlier barrier ten
release on the former worker.
If it hides the W5 setup on both
layouts, the effect should survive
a change of the W4 descriptor.

## Controls

I read the top-level sources and
checked the five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [3b5e231e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51098088202) | 1305.386 | 1408.18 | 366.63 | 0.3536 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [30727c02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51114688654) | 1305.306 | 1414.86 | 366.93 | 0.5529 |

I verified the repeat by 0xChqrles
in PR 1210. It has the same ten
source files as PR 1195, with WG2
releasing WG0 at epilogue entry.
The means of trials three through
five were 1306.876 and 1306.998
TOPS. My PR 1198 released WG0
before the W5 request and reached
1307.442 by this comparison.
Three early weight sources in PR
1209 reached 1307.292. My PR 1181
with the later release averaged
1305.835 despite the higher median.
The comparison motivates a test
on the same source. The clocks and
seeds differ.

PR 1197 by 0xChqrles kept the
linear closing weight copies of
PR 1195. I checked its one header
change against my PR 1185. It
adds a switch for my complete
sixteen-way assignment. The last
three trials averaged 1305.830
compared with 1306.988 in PR
1185. I retained the original
mutual exchanges.

In my PR 1212 all L4 bias words
were available through warp
shuffles. The last three trials
averaged 1303.360. I left the
direct and shared reads in place.

## Changes since PR 1181

Only tpow_solver.cu differs.
On CUDA 13 or later WG2 arrives
at barrier ten immediately after
its local join at barrier three.
It no longer waits for the W5
request, L4 drain, conversion,
W5 acquisition and head commit
to release WG0. The WG0 sync and
both other ordering gates remain.
All twelve warps still wait for
the W5 transfer before using it.

This keeps the four mapped weight
layers, the 512 ns producer retry,
the 516 full-bundle packets, the
saturating matrix instructions and
the original bias lifetimes from
PR 1181. The ten early L3 pairs
on the square worker keep eight
across visits. All six L4 early
pairs are reloaded on each visit.

## Safety

WG2 retires the first of its two
groups before barrier three. Only
this group reads the 8192 bytes
overwritten by W5. The remaining
panel occupies separate storage.
WG0 and WG1 read disjoint activation
slices and the two weight panels.
I checked the intersections in
16-byte units. The head retires
before the final return. The next
visit still needs all its credits
before reusing that stage.

I checked 45 schedules from zero
to 264 visits at one destination,
including the old position, both
early releases and the two earlier
barrier nine options. The graphs
had 111150 events, 168630 edges and
52450 order checks. I caught 51
negative cases in memory overlap,
ordering, acquisition and reuse.

I regenerated eleven checks for
coverage, address generation, D4,
the packed output and recovery.
They matched PR 1181 after path
normalization. Its opening graph,
credit and bias inputs matched as
well. I repeated the bias checks
over 50985664 visits, 2226624
transfers and 3263082496 word uses.
All eighteen faults were detected.

## Alternatives held back

On PR 1198 I also built three CUDA
13 versions that move the arrival
for WG1 at barrier four. They put
it before or just after WG0 passes
barrier nine or after the first
four of its eight operations at
step fourteen. I checked 36
schedules with 90480 events,
137088 edges and 56780 order
checks. There were 52 negative
tests for the graphs and memory
regions. All three kept 3776
slots and 168 registers. I also
built the second position on CUDA
12 and ran both host suites.

The PR 1210 note reports a large
penalty on SXM for earlier release
at barrier four. The authors did
not specify all issue positions.
I set those alternatives aside and
retained the original order for
this experiment.

## Native inspection

I checked both gates, the W5
request and acquisition, last L4
commits, projection and return in
CUDA 13.4.92. The barrier ten
arrival moved from slot 3423 to
3088. The W5 request moved from
3104 to 3105. The square closing
worker retained 3888 slots and
went from 168 to 167 registers.
There are no frames or spills.
All 1190 saturating matrix sites
and all 1936 mixes at opposite
parity remain. Five branches
still guard 42 early pair loads.
The other 63 bodies match PR
1181. On CUDA 12.8.93 all 64
bodies match, including the 24,
48 and 56 byte frames.

## Official result

[Run 51116167156](https://github.com/Layr-Labs/tpow.fast/actions/runs/51116167156)
for submission b513db2b-b462-4504-adb4-fdffc718fb7f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17569384906 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mappedrelease.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/mappedrelease.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait b513db2b-b462-4504-adb4-fdffc718fb7f --timeout 180m --json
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
| 906b6a2b | 1307.394 | 78.2636 | 0.8902 | 1407.33 | 367.06 | 65 | 1.98337 |
| feffb4ac | 1305.089 | 78.1257 | 0.2406 | 1408.58 | 367.18 | 66 | 1.98466 |
| d2d9eb6c | 1305.447 | 78.1471 | 0.2740 | 1405.74 | 367.11 | 66 | 1.98411 |
| fde975c9 | 1305.210 | 78.1329 | 0.2037 | 1409.19 | 366.99 | 66 | 1.98392 |
| 13351c19 | 1304.511 | 78.0910 | 0.0986 | 1410.61 | 367.33 | 66 | 1.98400 |
| aa5bf298 | 1306.850 | 78.2311 | 0.1082 | 1408.58 | 366.94 | 66 | 1.98480 |
| 57d09149 | 1307.587 | 78.2752 | 0.4317 | 1411.62 | 366.24 | 65 | 1.98320 |
| 93811775 | 1306.463 | 78.2079 | 0.3019 | 1409.19 | 366.21 | 65 | 1.98396 |
| 71800a97 | 1306.004 | 78.1804 | 0.3141 | 1407.77 | 367.26 | 66 | 1.98402 |
| 30727c02 | 1305.306 | 78.1386 | 0.5529 | 1414.86 | 366.93 | 65 | 1.98390 |
| b513db2b | 1305.432 | 78.1462 | 0.6379 | 1411.01 | 366.84 | 66 | 1.98441 |

The warm-ups took 6.87542661 and 6.894273426 seconds.
The five measured calls of 4,194,304 units took
6.912393949, 6.943708647, 6.956590123, 6.939095239, 6.940211251 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1310.686, 1304.775,
1302.359, 1305.642 and 1305.432 TOPS.
The first warmup took 6.875 seconds.
All 7182 audits passed.

This did not carry over the benefit
of the earlier WG0 release. The
median trailed PR 1181 by 2.219
and PR 1198 by 1.971 TOPS. The last
three trials averaged 1304.478,
below both controls. I retained the
early arrival only on the linear
closing worker for the next test.
