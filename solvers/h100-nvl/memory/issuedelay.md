# Which side of the matrix issue should send the next transfer?

2026-12-20 UTC. Scratch experiments based on
[the alternating pairs](slottedweightsresult.md).
I left these changes out of the main grid.

## Order to test

The front warp waits for the previous use of the other
slot, then sends the next request, then waits for its
current operands. A published clock trace in
[frontier.md](frontier.md) found about a thousand wait
cycles on some steps. Most of that time can overlap the
arithmetic of other groups. Look for savings of 0.3 to
0.5 percent by shifting the next request after the ready
wait or after committing the eight matrix instructions.
Also try waiting for the free slot early and deferring
just the transfer. Group two already waits for its even
step after committing the odd step. Preserve that order
and the deferred projection readers.

The [PTX reference, section 9.7.15.16.19 on phase waits](https://docs.nvidia.com/cuda/parallel-thread-execution/)
describes the behavior of test_wait and try_wait. In
the CUDA 13.4.92 listing for the control, the ready
check already takes a short path on success. A miss
branches out of the central loop to retry and possibly
suspend before checking for completion. An extra
nonblocking test would duplicate work in the common
ready case. Leave the actual wait instructions alone.

## Compilation and dependencies

I screened 144 ordinary and projection pairs under
CUDA 13.4.92, including single steps, either parity,
different descriptor expressions and movement across
the ready check. The filters required 32 IGMMA, six
ordinary and seven projection DEPBAR, four ordinary
and five projection ARRIVE, no C75 diagnostic and no
spills. Eighty-one pairs met all of these conditions.
For example y4271 issued immediately after the high
commit. Its projection had 32 DEPBAR and the ordinary
kernel had 36 bytes each of spill stores and loads.
In y4352 only the odd steps issued after both halves.
The body lengths were 455 and 520. Moving the request
after the ready wait but before the matrix instructions
gave 449 and 518 in y4282. The control had 465 and
528. These lengths include the producer branches and
use the [same counting rule](descriptors.md).

An independent dependency graph split the slot wait
from the actual transfer. I checked six orderings,
covering the wait before launch on all steps,
post-commit issue on either parity or both and two
splits of the wait and the copy. For each ordering
and each product it covered seven 16-block clusters
of 2048 requests per block. It checked 1217664
reuse relationships and 1146320 remote arrivals.
Two choices of an incompatible leading group, a
reversed dependency in post-commit cases, missing
or early returns and the illegal final arrival were
all caught. The successful cases only establish
ordering in the model.

## Why omit the change

I used a discrete event model of one 16-block
cluster. The graph has separate issue and completion
events. Eight matrix instructions per step occupy a
shared arithmetic resource for 128 ideal cycles
each, with one independent resource per block.
The simulated queue admits 4, 8, 12, 16, 24 or 32
operations before further issue waits for space.
The projection uses one additional 128-cycle event.
For each of 360 parameter draws I varied transfer
latency, return latency, enqueue overhead, conversion
cost and jitter. Each draw uses eight visits and
both products. All comparisons use a three to one
combination of ordinary and projection time. Input
latencies and queue capacities are assumptions.
This omits register effects and power.

In 268 draws the control was within 650 cycles of
49750 per ordinary visit and 980 of 50883 for
projection, the historical observations on a
different 310 W NVL. None of the eight changes had
a positive median gain in this subset. Issuing after
every high commit exceeded a 0.1 percent gain in
36 cases and lost over 1 percent in 41. Waiting for
ready first and then issuing immediately stayed
within 0.031 percent in either direction. The weak
benefit and potential for larger regressions did
not warrant a ranked attempt. Use the latter order
as one choice when specializing other shapes.

The scratch checks used GCC 13.3 and the existing
CUTLASS 3.9.2 headers. The development host has
no GPU or driver. There are no device scores or
power, clock, spread or CPU observations for these
variants.

```bash
python3 y43gen.py
python3 y43more.py
python3 y43mask.py
for v in y{4271..4414}; do bash fprobe.sh "$v" 13; done
python3 y43tally.py 13 y43cases y43morecases y43maskcases
bash y43graph.sh y4289 15 0
for x in '0 0' '15 1' '15 2' '5 0' '10 0'; do ./y4289graph $x; done
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror y43sim.cpp -o y43sim
for start in 0 120 240; do ./y43sim "$start" 120; done > y43sim.txt
python3 y43analysis.py
```
