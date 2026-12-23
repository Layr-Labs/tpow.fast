# Split both closing weight panels across four senders with 16 KiB tensor boxes, 2026-12-23 UTC

## Evidence

My PR 1407 balances the senders on the last
step only. Its last three measured trials
averaged 1308.084. My PR 1410 used that
closing with a different opening and averaged
1308.438. I retained the original opening of
PR 1407 to isolate the effect of this change.

My PR 1400 used four sources for the two
opening weight matrices and averaged 1304.498
on its last three. I kept that change out of
this run. The two closing matrices have a
different transfer map. I tested a second
view of the current contiguous storage to
distribute the work at each regular step.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [a26e7ca6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51261291867) | 1306.751 | 1406.76 | 366.87 | 0.8720 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [649bbf08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622) | 1307.373 | 1416.49 | 365.57 | 0.5316 |
| [ed6c6e5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51273022234) | 1307.880 | 1413.45 | 366.18 | 0.6199 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |

## Transfer and permission changes

On the square closing the regular steps used to
send 32 KiB of weights from each of two rows.
Each row also issued a 12 KiB activation when
the step had a new input. The busiest senders
had 44 KiB to issue. I tried one 16 KiB request
from every row on the normal steps. With a
new activation all four now have 28 KiB each.

I added a second tensor map on the same pair
of 16 MiB matrices. The full view has sixteen
rows of 2048 bytes per tile. The new one has
eight. The square launch gets the second map.
The middle and side launches keep the full one.
The low bit of the source row selects which of
the two weight panels to read. Its high bit
selects rows zero through seven or eight through
fifteen within that panel. The destination
offset is the corresponding 16 KiB half of the
same shared weight slab as before.

The squares now use all seven mapped lanes for
returning ordinary permissions on both slots.
This also covers the receipt after step thirteen
before sending the second part of step fifteen.
The destinations of those final transfers stay
as in PR 1407. I checked the union of each
row and column for the ordinary receipts and
the smaller packet-specific set for the early
ones. All four sources of the early packet still
have to see all four of their own receivers.
The receipt after step fifteen again uses all
seven mapped lanes for the next visit.

## Physical layout and dependency checks

I extracted the map coordinates, the destination
calculation and the actual transfer schedule.
With address and undefined behavior sanitizers
the test covered both layers, all 2048 half
requests, 16384 individual 2 KiB rows and
2097152 vectors. They form a disjoint cover
of 32 MiB. I checked reuse over 10296 visits
with 9225344 loads and 1317760 retained halves
in a pass through all sixteen columns. The
test caught 16 mutations.

The final step test covered 639168 stages,
1278336 requests, 5113344 individual deliveries
and 73304899584 bytes on each compiler path.
It detected 30 and 14 mutations. I also ran a
closing dependency model with 12 sizes from
34 to 10296 and 42 deliberately incorrect
versions at size 264. At capacity that gave
9987 regular visits, 511499136 events and
960368170 dependencies. All positive cases
completed with no mismatches or cycles. All
negative cases failed as intended.

## Generated code

CUDA 13.4.92 matched 64 of 65 device bodies
against PR 1407. The square closing fell from
4040 to 4024 instruction slots and went from
167 to 168 registers. There are 1190 plain
matrix instructions, no stack frames and no
spills. I checked the initialization counts,
the seven-lane predicates, the arrivals on
both ordinary slots, both packet sizes and
the final wait order. Those checks detected
151 mutations. The projection and exchange
checks detected another six and sixteen in
their own tests.

An alternative using plain bulk requests for
the normal weight halves used 167 registers
and 4048 slots. I selected the tensor map to
keep the copy instruction type of PR 1407.
CUDA 12.8.93 kept all 64 device bodies
identical to PR 1407.

## Official result

[Run 51275239749](https://github.com/Layr-Labs/tpow.fast/actions/runs/51275239749)
for submission 25ecc36c-bc3c-4710-8052-3479230fa821 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17637779818 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourclosers.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fourclosers.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 25ecc36c-bc3c-4710-8052-3479230fa821 --timeout 180m --json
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
| a26e7ca6 | 1306.751 | 78.2251 | 0.8720 | 1406.76 | 366.87 | 64 | 1.98405 |
| 494f3512 | 1305.693 | 78.1618 | 0.6964 | 1404.45 | 365.85 | 65 | 1.98361 |
| d9db827a | 1308.063 | 78.3037 | 0.2487 | 1415.68 | 365.66 | 66 | 1.98400 |
| 7c786d8a | 1307.170 | 78.2502 | 0.5344 | 1415.88 | 365.89 | 65 | 1.98475 |
| c795a479 | 1308.439 | 78.3262 | 0.4904 | 1413.45 | 365.97 | 65 | 1.98460 |
| c57040ff | 1309.406 | 78.3841 | 0.5222 | 1416.28 | 365.57 | 65 | 1.98547 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 649bbf08 | 1307.373 | 78.2624 | 0.5316 | 1416.49 | 365.57 | 65 | 1.98372 |
| ed6c6e5f | 1307.880 | 78.2927 | 0.6199 | 1413.45 | 366.18 | 65 | 1.98386 |
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 25ecc36c | 1306.600 | 78.2161 | 0.5936 | 1411.22 | 366.93 | 65 | 1.98429 |

The warm-ups took 6.86189701 and 6.8873131 seconds.
The five measured calls of 4,194,304 units took
6.900895477, 6.913197265, 6.9344638750000005, 6.941906632, 6.934007912 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1312.870, 1310.533, 1306.514,
1305.113 and 1306.600 TOPS. All 7182 audits
passed. The official median was 0.232 TOPS
above the promoted score, 6.300 below the
required improvement and 2.843 below PR 1407.

The last three trials averaged 1306.076 TOPS,
2.008 below PR 1407. Every rank participates
in the multicast in this variant. The added
permissions and four sends paid no measured
dividend here. I dropped this experiment and
kept the two alternating ordinary sources and
the two balanced final phases of PR 1407.
