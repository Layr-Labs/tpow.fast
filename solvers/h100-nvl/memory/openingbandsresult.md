# Share twelve bands in the opening ring with the deferred warp one publication, 2026-12-22 UTC

## Hypothesis

The first pair uses the two-sweep
input and delayed publication by
warp one. It now has a different
arrival schedule from the older
tests of compact Y1 buffers. If
L1 has at least two steps of
slack and the smaller ring keeps
the next set of panels in L2,
we could cut the stalls on L2
input reads. Saving 56 cycles
in 17160 visits at 1410 MHz
would save about 0.68 ms per
17160-visit launch. This is
a timing budget for the change.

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
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [b513db2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51116167156) | 1305.432 | 1411.01 | 366.84 | 0.6379 |
| [e188a0f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51117641749) | 1294.661 | 1421.76 | 369.07 | 0.4307 |

The last three trials of PR 1198
averaged 1307.442 TOPS. I kept its
early release, linear closing
weights and original Y3 page pair.
PR 1209 had a higher median and
a later mean of 1307.292. PR 1213
combined the earlier release
with the PR 1181 mapped closing
weights and averaged 1304.478
in the last three trials.

PR 1214 delayed the return of
the closing ring from step ten
to twelve. It cost 12.742 TOPS
despite saving 384 KiB. I did
not carry it forward. Here the
opening return moves from step
eight to ten and has four more
steps before the end of the visit.

## Geometry

Only schedule.cuh differs from
PR 1198. I moved kY1Prefix from
ten to twelve, added compile time
checks on its range and parity,
and corrected a stale comment
about the closing ring.

For a pair of rows the two
views of 32 panels each overlap
by 24 panels. Each panel spans
49152 bytes with two 12288 byte
slices per row. The second row
pair starts 40 panels after the
first. Across both pairs the
span falls from 4325376 bytes
to 3932160. The allocation,
supplemental input and Y2
output stay unchanged.

## Dependencies

On even visits L2 starts at the
higher address and reads bands
0 through 15 in order. The first
twelve share the lower end of
that view with the preceding or
following odd visit. On odd visits
L2 starts at the lower address
and reads pairs of bands in the
order 14, 15, 12, 13 down to
0, 1. Its first twelve share
the upper end of the view.

The elected issuer has requested
step eleven when it commits step
ten. It checks slot one at phase
one for the completion of step
eleven. Then it returns one credit
to the row. The sixteen consumer
returns combine with the 48
producer publications to let
L1 overwrite the intersection.
All remaining reads are private
to the current view. I kept
the readiness check by warp one,
the publisher wait on the issuer
and both supplemental returns.

## Tests

I ran a separate overwrite model
with the first writer using the
entire intersection as soon as
the last credit arrived. I checked
the row, column, visit, offset,
issue order, dependency and
turn steps against independent
indexing at 12 KiB granularity
for 8, 10, 12 and 14 bands.

Each layout covered 17160 visits,
1098240 per-block returns and
4392960 half reads. Of these
549120 were at steps zero and
fifteen. The twelve-band case
had 3294528 overwritten halves.
Ten injected faults per layout
were caught. A separate address
test checked 17308160 activation
half-panels and 65536 opening
weight vectors.

I regenerated the opening graph
for the new return. I checked
34, 37, 263, 264, 265, 528, 1056,
2112 and 17160 visits. The last
case covered 873238080 events,
1495594960 edges and 3294528
order checks. No cycles or
mismatched credits. The negative
tests caught 30 altered cases
across the two exchanges. The
coverage, host, walk, dirty
buffer, credit, bias and D4 tests
matched the controls after path
normalization.

## Native inspection

On CUDA 13.4.92 only the three
opening bodies differ, including
the side kernel that also handles
embedding. The square worker has
164 registers, 113 phase checks
and 46 bulk or tensor copies.
For 8, 10, 12 and 14 bands its
slot counts are 4664, 4664, 4672
and 4672. I checked the second
slot phase test before the release
in all three bodies. All 1190 plain
matrix sites and all 1936 mixes at
opposite parity remain. No spills
or frames.

On CUDA 12.8.93, 60 of 63 bodies
match the parent. The 24 byte
opening frame and 56 byte closing
frame remain. The square opening
body goes from 3632 to 3656 slots.

## Official result

[Run 51119292840](https://github.com/Layr-Labs/tpow.fast/actions/runs/51119292840)
for submission cf493ff7-57c4-4de0-bf86-92ba5fcc96c8 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17572953971 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/openingbands.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/openingbands.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait cf493ff7-57c4-4de0-bf86-92ba5fcc96c8 --timeout 180m --json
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
| fde975c9 | 1305.210 | 78.1329 | 0.2037 | 1409.19 | 366.99 | 66 | 1.98392 |
| 13351c19 | 1304.511 | 78.0910 | 0.0986 | 1410.61 | 367.33 | 66 | 1.98400 |
| aa5bf298 | 1306.850 | 78.2311 | 0.1082 | 1408.58 | 366.94 | 66 | 1.98480 |
| 57d09149 | 1307.587 | 78.2752 | 0.4317 | 1411.62 | 366.24 | 65 | 1.98320 |
| 93811775 | 1306.463 | 78.2079 | 0.3019 | 1409.19 | 366.21 | 65 | 1.98396 |
| 71800a97 | 1306.004 | 78.1804 | 0.3141 | 1407.77 | 367.26 | 66 | 1.98402 |
| 30727c02 | 1305.306 | 78.1386 | 0.5529 | 1414.86 | 366.93 | 65 | 1.98390 |
| b513db2b | 1305.432 | 78.1462 | 0.6379 | 1411.01 | 366.84 | 66 | 1.98441 |
| e188a0f5 | 1294.661 | 77.5014 | 0.4307 | 1421.76 | 369.07 | 66 | 1.98456 |
| c16725d6 | 1306.319 | 78.1993 | 0.3294 | 1410.00 | 367.16 | 66 | 1.98397 |
| cf493ff7 | 1305.977 | 78.1788 | 0.1555 | 1407.77 | 367.26 | 66 | 1.98388 |

The warm-ups took 6.893924243 and 6.909318962 seconds.
The five measured calls of 4,194,304 units took
6.93873212, 6.940951039, 6.930167188, 6.932098066, 6.937315049 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.711, 1305.293,
1307.324, 1306.960 and 1305.977 TOPS.
The first warmup took 6.894 seconds.
All 7182 audits passed.

The last three trials averaged
1306.754 TOPS. The full median
trailed PR 1198 by 1.426 TOPS
and the later mean trailed by
0.688 TOPS. The narrower spread
does not establish an improvement.
I reverted the opening change.
