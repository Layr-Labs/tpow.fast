# Return Y3 at step eight on the early release worker, 2026-12-22 UTC

## Hypothesis

PR 1214 reduced the live span
of Y3 by 384 KiB and added two
steps of waiting at the handoff.
It lost 12.742 TOPS. I am testing
the other side of the trade.
If we can save 100 cycles per
closing visit, 16645 visits at
1410 MHz would save 1.18 ms
per full launch. The risk is
extra cache pressure on W3 and
W4 from a larger buffer.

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
| [e188a0f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51117641749) | 1294.661 | 1421.76 | 369.07 | 0.4307 |
| [c16725d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51118415168) | 1306.319 | 1410.00 | 367.16 | 0.3294 |
| [cf493ff7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51119292840) | 1305.977 | 1407.77 | 367.26 | 0.1555 |

PR 1198 averaged 1307.442 TOPS
over the last three trials. The
higher medians in PR 1181 and
PR 1209 came with lower means
of 1305.835 and 1307.292 in
those trials.

The last three trials of PR 1214
averaged 1294.030, also well below
PR 1198. PR 1216 left the closing
exchange alone and reduced the
opening span by 384 KiB. That
run averaged 1306.754 in the
last three trials. I retained
the ten opening bands, early
barrier ten and two senders for
the upper weight panel used in
PR 1198.

## Geometry

Only schedule.cuh differs from
PR 1198. For CUDA 13 I selected
ten bands in the closing overlap.
The neighboring 32-panel views
share twenty panels. Each panel
in two rows spans 49152 bytes
with two 12288 byte slices per
row. The second pair of rows now
starts 44 panels after the first.
Neither the allocation nor the
supplemental region changes.

| Shared bands | Panel spacing | Bytes |
|---:|---:|---:|
| 8 | 16 | 4718592 |
| 10 | 12 | 4325376 |
| 12 | 8 | 3932160 |
| 14 | 4 | 3538944 |

## Safety of the handoff

The L4 reader starts on the low
address view on even visits and
uses bands 15 down to 0. The
overlap is exactly bands 6 to 15.
On odd visits the high address
view is read in pairs starting
1, 0, 3, 2. Bands 0 through 9
are the overlap and they are the
first ten in the actual order.

The issuer requests step nine
before starting the math for
step eight. After committing
that math it waits for slot one
at phase zero. The sixteen
issuers per row return one
credit each, combining with the
48 producer publications to
permit L3 to reuse the row.
The old reader still has six
private bands. The early split
of the final copy does not use
an overlapping address.

## Checks

I ran a separate overwrite model
with L3 writing the entire next
view immediately on return. The
model tracks visit, panel, row
and offset using the schedule
helpers and independent indexing
at 12 KiB granularity. I checked
the original twelve and the new
ten with 16645 visits, 1065280
returns and 4261120 reads each.
Of these 532624 used the special
turn or split step. With ten
bands the next view overwrote
2663040 half panels. Ten injected
faults per layout were caught.

I regenerated the closing graph
for the new return with explicit
checks on completion of the
issuer wait and both sides of
the return. I tested 34, 37,
263, 264, 265, 528, 1056, 2112
and 17160 input visits. The
last case covered 16645 regular
visits, 845041600 events,
1481570586 edges and 3207996
order checks. No cycles or
mismatched credits. The fault
runs caught 30 cases across both
exchanges at 264 input visits.

A separate address test checked
17308160 activation half-panels
and 65536 opening weight vectors.
The coverage, host, walk, dirty
buffer, credit, bias and D4 tests
matched the controls after path
normalization.

## Native inspection

On CUDA 13.4.92 only the three
closing bodies differ. The square
worker has 3768 slots, down from
3776. It keeps 168 registers,
101 phase checks and 42 bulk or
tensor copies. I checked the
return after the slot one wait,
both closing gates, W5 acquisition,
drain and stage release. All 1190
plain matrix sites and all 1936
mixes at opposite parity remain.
No spills or frames.

With ten bands on CUDA 12.8.93
the closing frame increased to
64 bytes from 56. I kept twelve
in that toolkit and recompiled
on both. All 63 CUDA 12 bodies
match PR 1198 and all 63 CUDA
13 bodies match the original
ten band test.

## Official result

[Run 51121435294](https://github.com/Layr-Labs/tpow.fast/actions/runs/51121435294)
for submission 7c4905c7-07fc-4686-95d4-3d743e02ba9e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17574247743 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/tenclosing.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/tenclosing.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 7c4905c7-07fc-4686-95d4-3d743e02ba9e --timeout 180m --json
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
| 7c4905c7 | 1305.810 | 78.1688 | 0.9298 | 1410.61 | 366.56 | 65 | 1.98425 |

The warm-ups took 6.861369801 and 6.8807908730000005 seconds.
The five measured calls of 4,194,304 units took
6.898300706, 6.929571104, 6.946869476, 6.9626669759999995, 6.938201894 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.363, 1307.437,
1304.181, 1301.222 and 1305.810 TOPS.
The first warmup took 6.861 seconds.
All 7182 audits passed.

The first measured call alone was
faster than the promotion threshold.
The median missed by 7.090 TOPS and
the last three averaged 1303.738.
The larger ring failed to establish
an advantage. I restored twelve
bands and the step ten return of
PR 1198.

I also rechecked the opening credit
test for PR 1216 with its separate
step ten expectation and phase one.
The lane model checked 468910080
cases, 1098240 Y1 returns and 18
faults. This check is in addition
to the overwrite and graph tests
reported for that entry.
