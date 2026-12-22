# Give the middle group an earlier start in layer four and release the projection gate before W5, 2026-12-22 UTC

## Hypothesis

At the end of layer four, group
one has to finish a projection,
reduce sixteen partials and reset
128 registers before it can start
the next visit. The order used by
PR 1198 leaves less time for this
than for group two. I want to
move the last multiply of group
one ahead of step fourteen of
group zero. If the middle group
can queue its projection sooner,
the matrix pipe may see fewer
empty cycles between visits.

The alternative costs two more
packet arrivals and several waits.
It also makes the compiled loop
larger. The official time will
tell us which cost dominates.

## Measured references

I checked all five trials for
each of these H100 NVL runs.
They used the 400 W limit,
driver 595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [085cc210](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177803290) | 1304.285 | 1406.15 | 367.03 | 0.3624 |
| [e226c463](https://github.com/Layr-Labs/tpow.fast/actions/runs/51178573166) | 1306.105 | 1409.80 | 366.59 | 0.2755 |
| [11c8e021](https://github.com/Layr-Labs/tpow.fast/actions/runs/51179243851) | 1305.797 | 1409.19 | 367.11 | 0.2233 |
| [2ed318f7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51182994085) | 1304.091 | 1410.81 | 367.56 | 0.2851 |

LotorSec’s PR 1285 changed all
four layers together and changed
the division of work. Its last
three trials averaged 1304.800.
My PR 1198 averaged 1307.442.
The difference cannot tell us
whether the closing schedule
helps independently. Here I use
PR 1198 for all other layers,
including the narrow groups,
and keep five strips at full size.
I retain the original two sources
for W4 on the early high panel.

## Layer four

I adapted the four X packets
and two-part step two from PR 1285.
They apply only to the 4 by 4
layer four clusters on CUDA 13.
I restored the CUDA 12 storage
size and made the extra template
requirements apply on use.

Group two commits the last two
halves. It signals group one
on gate four. It drains step
fourteen, returns its part on
gate six and joins gate eleven.
Once group one has also drained
step fourteen it can give back the
rows of groups one and two. After committing step fifteen,
group one lets group zero issue
step fourteen using gate nine.

I kept my change to gate ten from
PR 1198. Group two waits for the
high panel to retire and joins all
128 threads on gate three. It then
signals gate ten before requesting
W5. This allows group zero to
proceed with its last multiply.
Its slice cannot overlap W5.
The only overlap is 8192 bytes
of group two's upper X panel.

Group zero first posts the rest
of step fifteen. It acquires Y3 for
the next visit and waits for four
returns from the logical row. The
first packet supplies X to groups
one and two for step zero. The
second supplies only group one
for step one. The third supplies
group zero for step zero after the
ordinary gate six release.

Group two posts the fourth packet
after the signal on gate five and
the usual returns following all
three projection reads. It covers
groups zero and two for step one,
including the W5 slice. No packet
is requested past the last visit.

The first visit keeps the full
input transfers. A flag for the
second half of step zero starts
ready. Group one resets it after
its step zero retires. Group zero
sets it on committing each head.
Step two needs the high and low
credits from step zero. The first
visit's last packet of step two
also carries 1024 bytes of bias.
The Y3 ring credit still follows
the receipt of step eleven.

## Checks without a device

I extracted the transfer code and
compared addresses, slots, masks,
arrivals, byte counts and phase
bits against independent expected
values. I tested both split steps
on 16645 visits over all four
clusters. That gave 2130560 checks
and 17044480 packet deliveries.
I tested 532608 more combinations
for the four X packets over 16644
transitions, including 2130432
release votes. These two tests
caught all 29 injected faults.

I checked the source order and the
native gate sequence separately.
A dependency model for one receiver
with peer credits checked 20 cases
across the two gate positions,
including startup and the last
visit. It checked 164116 ordering
relations. The tests detected 99
ordering faults and two bad W5
ranges. Some removed edges were
still ordered through other paths.
The model abstracts warp timing
and cannot predict the score.

I expanded the row and column
routes on all sixteen ranks for
one, two, three and seven visits.
The resulting graphs checked 35414
orderings with gate four in place.
Gate eleven also orders the last
commits. A second graph with the
gate four edge removed passed the
same checks. I kept both waits in
this test to isolate the schedule.

The bias model checked 50985664
visits and detected all eighteen
faults. The outer coverage and
ring checks extracted the same
parameters as PR 1198. I checked
the earlier Y3 acquire before
packet zero separately.

Only the square closing function
changes on CUDA 13.4.92. It grows
from 3776 to 4752 static slots.
It still uses 168 registers. The
CUDA 13 build has no spills or
C751 diagnostics.
All 1936 inspected mixes use
opposite operand parity. In the
image, the wait for one group is
at slot 3876, gate three at 3883,
gate ten at 3884 and the W5 byte
declaration at 3890. All 63 CUDA
12.8.93 functions match PR 1198,
including its existing C7519
compiler message.

## Official result

[Run 51185802679](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185802679)
for submission af9ec309-f1a0-4e76-ac29-973438f63fa4 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17600949139 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlestart.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlestart.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait af9ec309-f1a0-4e76-ac29-973438f63fa4 --timeout 180m --json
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
| e226c463 | 1306.105 | 78.1865 | 0.2755 | 1409.80 | 366.59 | 66 | 1.98417 |
| 11c8e021 | 1305.797 | 78.1680 | 0.2233 | 1409.19 | 367.11 | 66 | 1.98458 |
| ab244916 | 1304.728 | 78.1040 | 0.1945 | 1410.41 | 366.41 | 65 | 1.98381 |
| 5133c912 | 1303.921 | 78.0557 | 0.2518 | 1408.18 | 367.52 | 66 | 1.98408 |
| 4df980d8 | 1305.118 | 78.1274 | 0.2668 | 1406.35 | 367.27 | 66 | 1.98410 |
| 97d416ef | 1303.117 | 78.0076 | 0.5279 | 1399.26 | 368.06 | 66 | 1.98345 |
| 2ed318f7 | 1304.091 | 78.0659 | 0.2851 | 1410.81 | 367.56 | 66 | 1.98349 |
| 5e049300 | 1306.475 | 78.2086 | 0.2391 | 1408.78 | 367.15 | 66 | 1.98453 |
| b14b5f85 | 1304.482 | 78.0893 | 0.3483 | 1408.78 | 367.28 | 66 | 1.98329 |
| 643145bd | 1305.077 | 78.1250 | 0.2469 | 1408.38 | 366.33 | 66 | 1.98455 |
| af9ec309 | 1305.067 | 78.1243 | 0.1949 | 1406.55 | 367.12 | 66 | 1.98466 |

The warm-ups took 6.8944872329999995 and 6.920995119 seconds.
The five measured calls of 4,194,304 units took
6.936194743, 6.949727229, 6.938219604, 6.942154838, 6.943781027 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.188, 1303.645,
1305.807, 1305.067 and 1304.761
TOPS. All 7182 audits passed.
The first warmup took 6.894 seconds.

The median was 0.782 TOPS above
PR 1285 at nearly the same clock.
It was 2.336 below PR 1198. The
last three averaged 1305.212
against 1304.800 and 1307.442.
This run gives no evidence that
the four packets pay for themselves
in layer four. I restored PR 1198
and separated the opening from
the closing change.
