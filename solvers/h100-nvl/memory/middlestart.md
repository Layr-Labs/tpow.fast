# Give the middle group an earlier start in layer four and release the projection gate before W5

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

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
