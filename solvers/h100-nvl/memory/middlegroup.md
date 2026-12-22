# Let the middle warpgroup queue four pairs of steps on the regular L3 side workers

## Hypothesis

On the four regular L3 pairs
each of the eight blocks loads
a full activation panel. The
middle warpgroup normally waits
for each step to finish before
issuing the next one. I want
to see whether keeping one
more step in flight on these
blocks reduces the wall time.
There is a competing effect.
This may delay each refill by
making the group that returns
the credit wait longer.

The older profile in e0037b79
reported 85.052 ms for the
side with zero wait, 80.587 for
the square and 81.294 for the
middle route. That was a
different build. The current
critical path may have moved.

I also checked the negative
result in 7d2d230f. That change
let the middle group run ahead
across the hidden path on an
older 1269.331 base. It gave
1241 TOPS. That implementation
used a wait for two groups. Here
I keep one group outstanding
and restrict the change to four
pairs in the body of the side
loop. The first and last four
steps keep their existing waits.

## Measurement controls

I compared the top-level source
and checked the five trial rates
for these H100 NVL runs with
CUDA 13.4, driver 595.112.07
and a 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [feffb4ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51108014418) | 1305.089 | 1408.58 | 367.18 | 0.2406 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [2a55b437](https://github.com/Layr-Labs/tpow.fast/actions/runs/51124729641) | 1305.618 | 1408.18 | 367.30 | 0.2875 |

My PR 1220 averaged 1305.959
on the last three trials with
full-height panel copies on
the narrow L3 paths. I reverted
that change and retained the
schedule of PR 1198 which gave
1307.442 on those trials. The
three-source upper weight copy
of PR 1209 gave 1307.292 in
those trials. I kept two sources
for this independent test.

## Wait and release order

The only changed file relative
to PR 1198 is tpow_solver.cu.
On CUDA 13 I use the existing
double-step path of group two
for group one too, only when
Regular equals one and the step
is in the range four to eleven.

At an even step the middle
group commits eight K32 matrix
instructions and keeps the
accumulator live. It takes the
next stage through the original
acquire path. After its next
eight matrix instructions it
commits the odd step. The
[wait for one group](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-multiply-and-accumulate-instruction-wgmma-wait-group)
completes the older step before
its shared storage is released.
The full wait and operand fences
precede the second release.
The same accumulator and matrix
instruction order are used.

Group zero still drains at each
step. The collector at barrier
six or seven requires a warp
from each group, 96 arrivals,
before it can release storage
to the two senders. Neither
the acquisition nor the next
request can skip that check.
The output publication, bias
loads, final projection and the
supplemental blocks are unchanged.

## Independent tests

I extracted the new decision and
wait path into a host trace. This
covered all thread identities in
the first visit for the regular
side on both compilers and the
two unaffected template choices
on CUDA 13. I ran each group
through the remaining 16644
visits. The trace checked 823488
steps, waits and releases, with
411744 even-step checks and
67088 new paired decisions.
All 12 negative cases failed
their assertions as intended.

I extended the event graph to
make the odd commit precede the
even credit for the new cases.
Each case checks both requesters,
both credit orders and completion.
I tested 34, 37, 263, 264, 265,
528, 1056, 2112 and 17160 launch
visits. At full size the closing
graph covered 16645 active L3
visits. Its 845041600 events and
1483168506 dependencies had no
cycle or mismatch. I checked
3207996 reuse relations and ten
new relations for each of 532640
modified pairs. The graph tests
also detected the injected faults.
I compared the coverage, dirty
buffer, walk, bias, addresses,
D4, host and credit tests with
the parent.

## Native inspection

I also built variants with a
longer side loop and more L3
routes. The former kept the
side at 4896 slots. The latter
grew the square body from 3776
to 3784 slots. I chose the
narrow test to isolate the side.

On CUDA 13.4.92, 62 of 63
bodies match PR 1198. The side
worker still has 160 registers
and 4896 slots. I checked the
native branch that skips the
even drain for groups one and
two. After the odd commit I
checked wait one, arrival six,
wait zero and arrival seven.
Counts of barrier, phase check,
matrix and transfer instructions
match the parent. There are
1190 plain matrix sites and
1936 mixes at opposite parity.
There are no frames or spills.

On CUDA 12.8.93, all 63 bodies
match PR 1198 including the
24 byte opening frame and
56 byte closing frame.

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
