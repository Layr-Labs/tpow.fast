# Select whole closing weight panels with one tensor coordinate, 2026-12-22 UTC

## Hypothesis

Try to reduce address work on
the critical path of each W3 and
W4 refill. Each source needs the
start of a 32 KiB panel. A 3D
map can accept its serial number
directly. Keep the early split
of PR 1209 for the final W4 panel.
Measure whether this approach
helps the whole worker.

## Controls

I recomputed all five official
rates for each entry on the
400 W H100 NVL with CUDA 13.4
and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [b4601822](https://github.com/Layr-Labs/tpow.fast/actions/runs/51139857190) | 1309.636 | 1409.80 | 366.11 | 0.3636 |
| [c7264430](https://github.com/Layr-Labs/tpow.fast/actions/runs/51151818388) | 1304.708 | 1405.34 | 367.36 | 0.7407 |
| [1de4b2ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51154058952) | 1305.654 | 1410.41 | 367.50 | 0.3256 |

PR 1229 from toufic0710 used a
2D map. PR 1237 retained it and
changed the packing selectors.
Their final three trials averaged
1306.416 and 1309.202. The first
trial of PR 1237 started cooler.
The selector change in my PR 1239
did not repeat the improvement
on the three-source schedule.

My PR 1209 averaged 1307.292 on
its last three trials. I retained
its allocation and gates. PR 1254
saved 402 MiB but averaged 1306.017
on those three trials.

## Tensor map

Only tpow_solver.cu differs from
PR 1209. I adapted the linear
weight map from PR 1229 and used
a dimension for complete panels.
W4 immediately follows W3. The
encoder checks that relationship.

A row contains 256 words of
eight bytes. Sixteen rows occupy
one panel. The full view contains
1024 panels. The two byte strides
are 2048 and 32768. The load
selects a box of 256 by 16 by
one starting at (0, 0, b).

For a panel p and column c, b
equals 16p + c for W3. W4 adds
512. Multiplying by the outer
stride gives exactly the previous
offset in bytes. No extra swizzle,
interleave or transformation is
applied. The copy keeps the
original destination, barrier,
multicast mask and cache policy.

The square closing block still
takes a separate path at step
fifteen on W4. The three early
senders issue 12, 12 and 8 KiB.
The last sender for X issues
12 KiB. The lower portion keeps
its two weight senders. The
high completion still accounts
for 45056 bytes and the remainder
for 69632. Both W panels stay
resident across the turn.

## Host verification

I extracted the map parameters,
block formula, weight issue
expressions and destination masks.
A host model replaced the PTX
calls and compared to byte offsets
computed independently. Every
word in all 1024 panels was checked.
I tested both layers, both visit
parities, every column and all
three cluster sizes in their
respective paths over 34 visits.

This deliberately covers a
superset of ordinary requests,
including the step handled by the
special split. It tests 76480
requests, 214144 destinations
and 7017070592 destination bytes.
I checked the two retained slots
on every reuse. Twelve injected
faults were caught per shape.

I also checked two planes of eight
rows and four planes of four rows
with their respective strides.
The split transfer program matched
PR 1209 byte for byte. It covers
1065280 receiver visits. The
separate split graph ordered 45056
events with 64 early and 80 later
reverse edges per cluster. It
caught all five injected faults.

I regenerated coverage, dirty
buffer, address walk, schedule,
credit, D4, bias and row graph
tests. These match the previously
checked controls after the same
route and path normalization.

## Native inspection

I compiled the original 2D
alternative and the three 3D
forms. On CUDA 13.4.92, compared
with PR 1209, only the three
closing bodies change. I accounted
for the added tensor argument
when matching the three symbols.

| Cluster | PR 1209 slots | New slots | Registers | 3D loads |
|---|---:|---:|---:|---:|
| 4 by 4 | 3776 | 3736 | 168 | 17 |
| 4 by 2 | 2136 | 2112 | 155 | 11 |
| 1 by 2 | 4896 | 5008 | 160 | 46 |

The square worker retains all
twenty 2D activation loads. The
new 3D loads use multicast on
both larger clusters. The 2D
alternative takes 3712 slots in
the square worker but requires
a row coordinate scaled by 16.
The choice here tests the direct
coordinate. Slot counts alone
cannot measure the refill cost.

The build has 1190 plain matrix
instructions and all 1936 counted
mixes at opposite source parity.
There are no frames or spills.
On CUDA 12.8.93 all 63 bodies
match PR 1209 with the original
24 and 56 byte frames.

## Official result

[Run 51156537804](https://github.com/Layr-Labs/tpow.fast/actions/runs/51156537804)
for submission ec4d2d33-4192-45fe-9a12-e90395567759 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17588028357 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/panelcoord.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/panelcoord.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait ec4d2d33-4192-45fe-9a12-e90395567759 --timeout 180m --json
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
| ea5a52d7 | 1305.839 | 78.1705 | 0.1813 | 1408.78 | 366.86 | 66 | 1.98421 |
| c1ead31b | 1305.958 | 78.1776 | 0.2315 | 1407.16 | 366.40 | 66 | 1.98489 |
| d61e7b95 | 1304.193 | 78.0720 | 0.2892 | 1409.59 | 367.39 | 66 | 1.98417 |
| 1ff20b53 | 1296.283 | 77.5985 | 0.5761 | 1398.04 | 369.35 | 66 | 1.98402 |
| c7264430 | 1304.708 | 78.1028 | 0.7407 | 1405.34 | 367.36 | 65 | 1.98434 |
| fdd01972 | 1306.361 | 78.2018 | 0.1811 | 1415.27 | 366.34 | 65 | 1.98424 |
| ebcc649d | 1302.760 | 77.9862 | 0.3304 | 1412.23 | 366.99 | 66 | 1.98389 |
| 1de4b2ff | 1305.654 | 78.1595 | 0.3256 | 1410.41 | 367.50 | 66 | 1.98318 |
| 564d2427 | 1303.262 | 78.0163 | 0.1660 | 1410.61 | 367.16 | 66 | 1.98422 |
| f2575a5f | 1306.390 | 78.2035 | 0.6454 | 1407.36 | 366.88 | 66 | 1.98410 |
| ec4d2d33 | 1306.551 | 78.2132 | 0.3195 | 1409.59 | 366.54 | 66 | 1.98435 |

The warm-ups took 6.890105129 and 6.913606775 seconds.
The five measured calls of 4,194,304 units took
6.952333474, 6.934266504, 6.930133459, 6.933509307, 6.938435638 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1303.156, 1306.551,
1307.331, 1306.694 and 1305.766
TOPS. All 7182 audits passed.
The first warmup took 6.890 seconds.

The median was 0.183 above PR 1177,
0.172 above PR 1229 and 1.036 below
PR 1209. The last three trials
averaged 1306.597 against 1307.292
for PR 1209. This direct coordinate
does not show a gain over the bulk
transfer. I kept the original W3
and W4 path.
