# Share fourteen bands of the Y3 ring and return them at step twelve, 2026-12-22 UTC

## Hypothesis

PR 1198 uses the Y3 ring to pass
the third output to the fourth
layer. At a row boundary the
reader still has four of sixteen
bands to consume when it returns
the shared region to the next
writer. Delaying the return by
two bands makes it possible to
trim 384 KiB from the working
set. This could reduce cache
pressure. It also narrows the
window in which L3 can start
writing the next row.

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
| [30727c02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51114688654) | 1305.306 | 1414.86 | 366.93 | 0.5529 |
| [b513db2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51116167156) | 1305.432 | 1411.01 | 366.84 | 0.6379 |

I retained my PR 1198. Its
last three trials averaged
1307.442 TOPS. PR 1209 changed
the early transfer of W4 and
averaged 1307.292 in those trials
despite its slightly higher
median. PR 1212 removed shared
pair loads in the projection but
averaged only 1303.360. I kept
the two early weight senders,
the original bias reads and the
earlier barrier ten in PR 1198.

I also tested the early gate on
mapped weights in PR 1213. It
measured 1305.432 with a later
mean of 1304.478. I restored the
linear closing copies.

## Layout

Only schedule.cuh differs.
I extended the even Y3 overlap
limit from twelve to fourteen
and selected fourteen. The
opening still uses ten bands.

Each band covers two panels.
For two rows, one panel spans
49152 bytes. Two views of 32
panels each can overlap by
twice the prefix. Their base
offsets differ by four panels
in the new arrangement. There
are two pairs of rows.

| Shared bands | Panel spacing | Bytes |
|---:|---:|---:|
| 8 | 16 | 4718592 |
| 10 | 12 | 4325376 |
| 12 | 8 | 3932160 |
| 14 | 4 | 3538944 |

The allocation is unchanged.
The supplemental ring is still
disjoint. The smaller span is
a working set calculation and
does not measure HBM traffic.

## Dependencies

On even visits L4 reads bands
15 down to 0. The first fourteen
therefore cover bands 2 through
15. On odd visits it reads pairs
in the order 1, 0, 3, 2 and so
on. The first fourteen cover
bands 0 through 13. Each shared
region ends at exactly this point
in its reader's order.

The issuer requests step thirteen
before the step twelve math.
After committing step twelve it
checks completion of the second
slot at phase zero. The sixteen
issuers for a row return one
credit each. Together with the
48 producer credits this permits
the next L3 epilogue to overwrite
the intersection. The reader
needs only its two private bands
for steps fourteen and fifteen.
The split transfers in the final
step stay within those bands.

## Verification

I modeled the writer taking back
the entire intersection as soon
as the return completes. I tracked
the exact panel, row and visit at
12 KiB granularity using the
schedule helpers and compared
them with independent indexing.
Each layout covered 16645 visits,
1065280 returns and 4261120 reads.
Of these, 532624 used the special
turn or split step. I detected
ten injected faults per layout.

I checked 17308160 activation
half-panels in the address test,
including the final closing visit,
and 65536 opening weight vectors.
The coverage, host, walk, dirty
buffer, credit, bias and D4 tests
matched the controls after path
normalization.

I regenerated the row graph
for the new cutoff and added
explicit checks of the issuer's
wait and the return chain. I
tested the closing graph for
34, 37, 263, 264, 265, 528, 1056,
2112 and 17160 input visits. The
full graph had 16645 regular
visits, 845041600 nodes,
1481570586 edges and 3207996
order checks. No cycles or
mismatched credits were found.
The fault runs caught 30 cases
at 264 input visits across both
exchanges.

## Native inspection

I compared the 8, 10 and 14 band
layouts against the original 12.
On CUDA 13.4.92 only the three
closing bodies differ. The square
worker has 3776, 3768, 3768 and
3776 slots respectively, 168
registers, 101 phase checks and
42 bulk or tensor copies. All
1190 plain matrix sites and all
1936 mixes at opposite parity
remain. I checked the release
after the phase check, the two
gates, W5 acquisition, drain
and return. No spills or frames.

With fourteen bands on CUDA
12.8.93, 60 of 63 bodies match.
The 24 byte opening frame remains.
The 56 byte closing frame is gone
and the closing square body falls
from 3936 to 3736 slots.

## Official result

[Run 51117641749](https://github.com/Layr-Labs/tpow.fast/actions/runs/51117641749)
for submission e188a0f5-f081-4f88-8d91-d0a48b36ba5e completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17569949863 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourteenbands.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourteenbands.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait e188a0f5-f081-4f88-8d91-d0a48b36ba5e --timeout 180m --json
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
| e188a0f5 | 1294.661 | 77.5014 | 0.4307 | 1421.76 | 369.07 | 66 | 1.98456 |

The warm-ups took 6.9260344830000005 and 6.957682692 seconds.
The five measured calls of 4,194,304 units took
6.97941452, 7.004088039, 6.997950888, 6.996638065, 7.009525145 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1298.100, 1293.527,
1294.661, 1294.904 and 1292.523 TOPS.
The first warmup took 6.926 seconds.
All 7182 audits passed.

This lost 12.742 TOPS from PR 1198
despite a higher median SM clock.
The final three trials averaged
1294.030. The smaller span did
not make up for the later handoff
on this schedule. I restored the
twelve band Y3 layout for the
separate test of Y1.

The loss agrees with the earlier
experiment in fourteenbandsresult.md
on the slower 9e74cfee base. The
deferred opening publication and
the newer L4 gates did not fix the
cost of this layout.
