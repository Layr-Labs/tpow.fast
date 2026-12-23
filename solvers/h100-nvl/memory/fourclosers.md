# Split both closing weight panels across four senders with 16 KiB tensor boxes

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
