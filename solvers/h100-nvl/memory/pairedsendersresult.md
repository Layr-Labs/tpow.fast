# Give every source one activation slice and one weight half in the final layer four step, 2026-12-23 UTC

## Evidence

I am continuing from PR 1405. The median rose
from 1308.797 on PR 1398 to 1309.406 with
equal upper and lower sizes. Their last three
readings averaged 1308.145 and 1308.092. I
cannot separate that difference from run
variation. The high phase now gives every
source one request. The late phase still
concentrates two on some sources. This test
keeps the first phase fixed and changes the
second one.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [2ac2e707](https://github.com/Layr-Labs/tpow.fast/actions/runs/51100747155) | 1307.003 | 1410.20 | 366.96 | 0.2192 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |
| [20b96d5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51227949224) | 1306.155 | 1410.41 | 367.11 | 0.2353 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [b27c052c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143) | 1306.921 | 1414.52 | 366.73 | 0.5910 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [7c786d8a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51264143122) | 1307.170 | 1415.88 | 365.89 | 0.5344 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |

## Source assignment

The previous division has four sources with
two requests in the lower packet and four
with none. The other eight have one request
each. At a given time one of the late sources
issues 28 KiB. This schedule gives all sixteen
sources exactly one request per phase. It
keeps the existing 12 KiB activation and 16 KiB
weight pieces, avoiding any split at an
unaligned position.

Consider a four by four cluster in the square
closing. Let r and c be the logical row and
column of a source, and d their xor. In the
first phase the sources with d equal to two
or three send one half of the 24 KiB upper
input to their own row. The others send one
half of the 32 KiB upper weight to their own
column. In the second phase the role of each
rank reverses. Each sender of the lower input
chooses the first or second half with the
inverted low bit of d. Each sender of the
lower weight chooses its half with the low bit
of r. This selects exactly two complementary
halves of each kind per receiver. Each rank
issues 28 KiB in total across both phases.

The upper permissions and the 57344 bytes due
on each barrier remain as in PR 1405. The late
permissions must change. The same lower barrier
is still used on other steps. It expects three
arrivals on rows zero and one and seven on
rows two and three. For a sender in the first
two rows I ask for three remote permissions
on the sender's active axis. Its own storage
is protected by the local drain. For a sender
in either of the last two rows I retain the
union of row and column, including the local
permission. There are unused permissions here
because the count for the ordinary odd steps
is fixed. Dropping those unused arrivals
would leave the phase incomplete.

I inverted these sets for each receiver using
the same seven mapped lanes. This produces a
16-entry table of lower masks. The high phase
still requires the earlier first K128 group
of step thirteen to finish and the three
participating warps to join. The low phase
still requires the second group to finish.
The membership and order of gates nine, four
and ten, the first layer sweeps, the reuse
of weights at turn boundaries and the final
projection are unchanged.

## Functional checks

I compared the worker files, then extracted the
actual assignments, map, waits and lower mask
predicate. I exercised both compiler paths
with address and undefined behavior checks.
Each path covers 9987 visits, four clusters
and sixteen ranks, making 639168 stage checks.
The 1278336 requests deliver 73304899584 bytes
to 5113344 individual destinations. I checked
the source, target address and exact coverage
of each 256-byte segment. Each lower writer
has the required three or seven permissions.
Every receiver of a lower request belongs to
the permission set or is the issuing rank
protected by program order. The test rejected
30 injected faults on the CUDA 13 path and
14 on the older one.

The dependency model uses the actual upper and
lower masks independently. I checked the
final upper retirement, readiness and reuse
of the next visit. It covered twelve sizes
from 34 to 10296. At capacity there are 9987
regular visits, 511499136 events and 910992442
dependencies. All completed without credit
mismatch or cycle. It caught the 37 injected
ordering and credit faults at size 264. I
also tested the other role assignment with
the same sender retaining its axis in both
phases. It passed the address checks. I chose
the alternating roles here to balance total
bytes between sources.

## Generated code

CUDA 13.4.92 matched 58 of 65 device bodies
byte for byte against PR 1405. In six more
bodies I checked every differing instruction
and found only the 16-byte shift of constant
addresses due to the new table. The square
closing went from 4048 to 4040 instruction
slots and stayed at 167 registers. There are
1190 plain matrix operations and no frame
or spill. I checked the earlier retirement,
both table accesses, both 56 KiB arrivals,
the copies and the waits between the final
matrix instructions. The native checker
detected 35 changes. The projection release
and exchange checks caught six and sixteen.
All 64 CUDA 12.8.93 bodies matched PR 1405,
including the original frame size.

## Official result

[Run 51270898506](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506)
for submission 074f8acf-638b-4384-9395-ca801b7d8d20 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17635134669 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedsenders.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedsenders.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 074f8acf-638b-4384-9395-ca801b7d8d20 --timeout 180m --json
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
| 8078a530 | 1307.873 | 78.2923 | 0.6322 | 1412.23 | 365.49 | 65 | 1.98491 |
| 14dd1b34 | 1308.476 | 78.3284 | 0.9655 | 1405.74 | 366.65 | 64 | 1.98431 |
| 5ca45c90 | 1308.797 | 78.3476 | 0.3904 | 1420.74 | 365.74 | 65 | 1.98436 |
| b27c052c | 1306.921 | 78.2353 | 0.5910 | 1414.52 | 366.73 | 65 | 1.98434 |
| a26e7ca6 | 1306.751 | 78.2251 | 0.8720 | 1406.76 | 366.87 | 64 | 1.98405 |
| 494f3512 | 1305.693 | 78.1618 | 0.6964 | 1404.45 | 365.85 | 65 | 1.98361 |
| d9db827a | 1308.063 | 78.3037 | 0.2487 | 1415.68 | 365.66 | 66 | 1.98400 |
| 7c786d8a | 1307.170 | 78.2502 | 0.5344 | 1415.88 | 365.89 | 65 | 1.98475 |
| c795a479 | 1308.439 | 78.3262 | 0.4904 | 1413.45 | 365.97 | 65 | 1.98460 |
| c57040ff | 1309.406 | 78.3841 | 0.5222 | 1416.28 | 365.57 | 65 | 1.98547 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |

The warm-ups took 6.847876212 and 6.876420143 seconds.
The five measured calls of 4,194,304 units took
6.892207944, 6.91522647, 6.931548476, 6.918955691, 6.927936486 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1314.524, 1310.149, 1307.064,
1309.443 and 1307.745 TOPS. All 7182 audits
passed. One trial crossed the promotion rate.
The official median was 3.075 TOPS above the
promoted score, 3.457 short of the requirement
and 0.037 above PR 1405.

The median time improved by just 0.195 ms.
The final three averaged 1308.084, essentially
the same as 1308.092 on PR 1405. These times
do not establish a repeatable advantage.
I kept the even assignment to test the
synchronization cost of the same packets.
