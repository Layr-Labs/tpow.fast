# Give every source one activation slice and one weight half in the final layer four step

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

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
