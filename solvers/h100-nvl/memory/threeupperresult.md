# Share the early L4 weight transfer among three sources, 2026-12-22 UTC

## Hypothesis

Each routed closing block sends an
early packet for the last L4 step
or waits for others. Three of the
four possible senders in a column
are active. Their largest request
is 16 KiB. I used the fourth sender
to reduce the maximum to 12 KiB.
This can help only if the longest
request matters more than the extra
command and return.

## Controls

I read the top-level sources and
checked all five trial rates for
these H100 NVL runs at the 400 W
setting on CUDA 13.4 with driver
595.112.07. Spread is a percentage.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [906b6a2b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51107255685) | 1307.394 | 1407.33 | 367.06 | 0.8902 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [d2d9eb6c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108821907) | 1305.447 | 1405.74 | 367.11 | 0.2740 |
| [fde975c9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51109629348) | 1305.210 | 1409.19 | 366.99 | 0.2037 |
| [aa5bf298](https://github.com/Layr-Labs/tpow.fast/actions/runs/51110405788) | 1306.850 | 1408.58 | 366.94 | 0.1082 |

PR 1207 by 0xChqrles isolated my
input slabs on the gate in PR 1195.
I checked the sources against the
union in PR 1205. PR 1207 reached
1305.688 TOPS in the last three
trials on average. The corresponding
mean for PR 1195 was 1306.998.
PR 1198 with the dense ring and an
earlier release reached 1307.442.
These runs have different clocks
and seeds so I use those numbers
to choose a control only.

My PR 1208 reduced the early X
transfer. It reached 1306.550 on the
last three trials. The biggest early
transfers remained the two 16 KiB
weights. I restored PR 1198 for
an independent test of those.

## Change since PR 1198

Only tpow_solver.cu differs. I kept
the two original 12 KiB activation
transfers per panel, dense Y3 and
linear W4. I changed the upper
weight senders only on step fifteen
of the square closing cluster on
CUDA 13 or later.

Let d be the XOR of row and column
in the route from PR 628. Every
logical column and every logical row
contains each value exactly once.

| d | Original | New |
|---:|---|---|
| 0 | W bytes 0 to 16383 | W bytes 0 to 12287 |
| 1 | W bytes 16384 to 32767 | W bytes 12288 to 24575 |
| 2 | X bytes 12288 to 24575 | Unchanged |
| 3 | Idle | W bytes 24576 to 32767 |

The X sender multicasts along the
row. The other three multicast
down the column. Each receiver
gets 45056 early bytes and 69632
later bytes. The two completion
barriers keep their sizes and phases.
All addresses keep 4 KiB alignment
relative to the stage and matrix.
The two W panels stay resident on
the turn into step one.

## Ownership

I recomputed the high return mask
in the lane order used by PR 1134.
Each receiver has seven possible
lanes. I set exactly four bits for
the X source and three W sources.
The old table used three. Each source
still needs four votes from its four
receivers. Every block now waits
before issuing the early copy.

The first warp of WG0 returns the
high credits after retiring its
upper operand group at step thirteen
and joining the two other groups at
barrier seven. The send precedes
the wait on every rank. WG0 still
drains the lower group before the
second return. The low credit table
and other steps are unchanged.

## Verification

I extracted the actual copy routine
and return table, using checked host
calls for the PTX. I compared the
packet origin and range with an
independent reference and checked
all 448 intervals of 256 bytes in
each receiver. I included both
parities, every square cluster,
all 16645 visits and all sixteen
ranks. This gives 1065280 receiver
visits. The 2396880 requests reached
9587520 destinations, up from
8522240 on the earlier routing.
Both deliver 122174832640 bytes.

I checked the 64 early and 80
ordinary reverse edges per cluster.
A separate graph of the split
handshake ordered 45056 events over
256 visits. I checked for missing
writers and cycles. Both three-way
splits caught 14 transfer faults
and five graph faults each. I also
checked the old compiler path.

I regenerated coverage, dirty buffer,
host schedule, walk, bias and row
graph tests from PR 1183. For the
unrelated bias and graph comparisons
I normalized the high return table,
which has its own check above.
Credit, address and D4 tests matched
PR 1160 and PR 1181 after path
normalization.

## Native inspection

I also tested a split of 11008,
11008 and 10752 bytes. I chose the
4 KiB aligned version because the
largest early command including X
is 12288 bytes in either case.

On CUDA 13.4.92 both options retain
3776 slots and 168 registers. The
square closing worker has the same
counts of multicast instructions,
phase checks and barriers. One more
source uses the same weight site.
I checked the gate order, W5 request,
acquisition, drain and stage return.
The remaining 62 bodies are byte
identical. There are no frames or
spills. All 1190 plain matrix sites
and all 1936 mixes at opposite parity
remain. On CUDA 12.8.93 all 63 bodies
match PR 1198 and retain the prior
24 and 56 byte frames.

## Official result

[Run 51111800425](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425)
for submission 57d09149-9f20-4a03-9665-938a0ec3cb4a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17569417466 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/threeupper.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/threeupper.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 57d09149-9f20-4a03-9665-938a0ec3cb4a --timeout 180m --json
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
| 57d09149 | 1307.587 | 78.2752 | 0.4317 | 1411.62 | 366.24 | 65 | 1.98320 |

The warm-ups took 6.864692099 and 6.888919825 seconds.
The five measured calls of 4,194,304 units took
6.908629608, 6.938494098, 6.9287733750000005, 6.925776551, 6.936481385 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1311.400, 1305.755,
1307.587, 1308.153 and 1306.134 TOPS.
The first warmup took 6.865 seconds.
All 7182 audits passed.

The median was 1.219 TOPS above the
promoted worker. The required score
was 1312.89984. This was my second
highest median at that point, only
0.064 behind PR 1181. The last three
trials averaged 1307.292 compared
with 1307.442 for PR 1198. That
difference cannot settle which
weight schedule is better. I kept
the two-sender version for the
next independent test.
