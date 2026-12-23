# Finish the preceding output during the last full opening while keeping the CPU join event

## What changed after PR 1381

The peak CPU usage on my 66-grid run was back at 1.98310.
The median was still 1302.548 TOPS. Revisiting the trace
of the scheduling loop exposed a separate cost. A
16,384-unit guard causes two consecutive full batches to
launch their own final output kernels when a positive
remainder fits into a single grid. With my previous
change, the host waits on the closing event of the last
full batch. It can also use the opening of that batch
to finish the output of the one before it.

PR 1381 is the direct comparison. The first two 66-grid
runs here are earlier entries from 0xChqrles. I included
their nearby controls at 65 grids. The two versions have
different closing and side code, so these rows establish
the size of the observed variation and the CPU question.
They do not separate the timing effect of one extra
output kernel.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [e8b691a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51234423007) | 1304.829 | 1406.96 | 367.60 | 0.2318 |
| [8f330f6e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51235099117) | 1306.528 | 1408.58 | 366.87 | 0.3442 |
| [754faccf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236219872) | 1303.401 | 1408.58 | 367.48 | 0.3756 |
| [f04a260a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51236888789) | 1304.391 | 1405.34 | 367.32 | 0.5044 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [5a93eb03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243675999) | 1302.548 | 1405.14 | 367.53 | 0.5260 |
| [2888ee04](https://github.com/Layr-Labs/tpow.fast/actions/runs/51244166073) | 1305.452 | 1405.95 | 367.32 | 0.4479 |

## How the host decides

The normal condition for handing output to the following
full opening still applies when more than two full
batches and the host capacity remain. I added a narrower
case. It requires a running CPU producer, the split
graphs, and between one and 12,672 units left after
two full batches. The remainder must exceed the completed
CPU count plus 4096. That reserve is the one the original
scheduler used to decide which complete grids were safe
to issue.

This commits the next full opening to finish the output
of its predecessor. I keep it full even if the CPU
finishes more work while the two batches run. The same
condition held on the old long path because the remainder
exceeded the whole CPU capacity. With the new condition,
a late advance may instead require clipping the CPU
suffix. Only the very last completed units are used, so
the first CPU unit still follows the last GPU unit.
The CPU producer's admission, limits and result storage
are unchanged.

For example, with 4,194,304 total units the split is
five times 836,352 plus 12,544 before CPU coverage.
At 4300 completed units the remaining capacity of the
last grid above those completions is 8244. In that case
there is room for the reserve. At 8448 completed units
we are exactly on the boundary and keep the original
decision. The choice is made from the live stream
length and progress.

## Output order and graph selection

An opening with a previous output uses the capture
that receives the preceding input descriptor and
result slot. The opening's four embedding blocks
read the previous projection. This is the same
consumer used by the earlier full batches. The
existing capture also copies the admission word
to the preceding status block. The host records
the preceding done event after that opening.

For the last full batch, the closing capture
leaves its own output to the caller. The stream
records the event used to join the CPU producer,
then runs this full digest. The previous output
can be delivered as soon as the opening finishes.
The current slot gets its own normal completion
event after the digest. The first event and the
last refer to different buffers. The host still
checks all three admission words before delivery.
The final partial GPU batch never needs to finish
any preceding output.

I used the existing graph function with its
consume_prev argument. The partial prefinal
branch and the direct fallback retain their
original paths. No extra partial buffer, shortened
digest, special input case or skipped work is
involved. The logic that computes the number of
packed units and maps the remaining partials
stays inside the original kernels.

## Testing the overlap

I extracted the scheduling decisions, graph dispatch,
events and CPU join into a C++ host test. It checks
the flags independently against the two reserve
conditions, queues each output once and verifies
a contiguous GPU prefix followed by a clipped CPU
suffix. I exercised both parities, the boundaries
on each side of the progress test, every residue
modulo a batch, delayed completions and random
stream lengths. I also ran configurations with CPU
or graphs turned off.

| Grids | Schedules | Added overlaps | CPU progress reached or crossed the remainder |
|---|---:|---:|---:|
| 66 | 3317380 | 53934 | 71 |
| 65 | 3279364 | 53919 | 81 |
| 55 | 2899204 | 53993 | 88 |
| 67 | 3355396 | 53900 | 64 |

For each size 24 injected faults were detected,
including missing the previous event, the wrong
completion slot, losing a deferred result,
shrinking an opening already promised to a previous
output, and admitting the exact reserve boundary.

I separately extracted the pending-output drain
and modeled the two slots and graph status around
it. Of 44,928 schedules, 39,904 exercised admission
failures. The replay path recomputed 78,272 batches
in total. I checked the order, widths, completion
events and exact count at delivery. This test
rejected 14 faults in admission checks, replay,
clearing or output order. Both tests used address
and undefined behavior sanitizers. They model
stream ordering and cannot test device timing.

## Device comparison

All 64 CUDA 13.4.92 kernel bodies match PR 1381
byte for byte. All 63 CUDA 12.8.93 bodies also
match their counterparts. The full opening has
17,424 visits with the same early acquisition,
and the closing has 16,901 regular visits and
523 supplemental packets. There are no changes
to tensor maps, numerical operations, launch
dimensions or the device code for the two ways
of finishing an output. A shorter schedule only
helps if this extra work fits on the opening's
embedding blocks without slowing the other
consumers.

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
