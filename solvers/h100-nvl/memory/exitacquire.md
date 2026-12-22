# Acquire each mapped row once when its epoch reaches the threshold

## Hypothesis

Each retry in the two row waits currently
invalidates cached data. A failed poll
does not authorize a transfer. I tested
one acquire on successful exit from
each wait. This retains the opening and
closing schedules from PR 1145.

## Comparison

I verified the ten top-level file hashes
and recalculated the medians below from
the public run archives. These are H100
NVL measurements at 400 W with CUDA 13.4
and driver 595.112.07. Each run used
separate seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [4c0b78fc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51015302138) | 1303.546 | 1413.65 | 366.59 | 0.3760 |
| [634de602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51045659575) | 1303.594 | 1411.22 | 367.62 | 0.1151 |
| [b0147533](https://github.com/Layr-Labs/tpow.fast/actions/runs/51047002475) | 1302.631 | 1406.35 | 367.74 | 0.2315 |
| [ba36dfce](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048329767) | 1303.873 | 1409.39 | 367.18 | 0.2446 |
| [7ca92863](https://github.com/Layr-Labs/tpow.fast/actions/runs/51048998673) | 1303.266 | 1409.59 | 367.20 | 0.1633 |
| [969afb6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51050922116) | 1300.267 | 1403.31 | 368.57 | 0.0847 |
| [f52533e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51052223273) | 1295.746 | 1416.49 | 368.68 | 0.3166 |
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |

My [PR 1145](mixedmappedresult.md) combined
the continuous schedule from PR 1096
with dumbjack's PR 1136. Its 0.178 TOPS
advantage over PR 1136 was well inside
both observed spreads. I used PR 1145
to keep the two mapped paths and the
partial bundle in the experiment. I
kept the 2D activation transfers and
the delayed projection resets. Disabling
the transfers helped PR 1137 relative to
PR 1134 but lost ground in PR 1140 relative
to PR 1136. I kept the original projection
after checking the PR 1142 measurement.

## Changes

I adapted the polling scheme used in
the 32-credit path of PR 1096 to these
64-credit waits. I changed the initial
and retry loads in y1_epoch_wait and
y3_epoch_wait to ld.relaxed.gpu.global.u32.
Both paths leave through fence.acquire.gpu
and the reader still executes the global
async proxy fence after the acquire.
All four loads and the fences are volatile
asm with memory clobbers. I kept the
512 ns backoff on a failed Y3 producer poll.

The successful load and the following
acquire fence form the acquire pattern
at the same scope as the release updates.
I left the atomics, lane selection and
data dependencies in place. The code only
uses failed observations to decide whether
to poll again. No row access can proceed
on the strength of a failed observation.

## Conditions for reuse

Each of 16 publishers adds three after
the block barrier on an ordinary visit.
On the final visit three groups per block
each publish one. The consumer waits
for 64v+48 and the next writer needs
64v+64 including the sixteen returns.
The highest counts for 17160 and 16644
visits are 1098240 and 1065216. I kept
the unsigned greater-or-equal exit test
because a waiter can observe a later count.

## Wait tests

I extracted both wait bodies and modeled
loads, fences and delay calls on the host
with bounds and undefined behavior checks.
I used 16 traces per row, direction and
visit. They include immediate success,
96 retries, exact values and overshoot.
These tests check control flow. They do
not simulate GPU memory ordering.

| Event | Count |
|---|---:|
| Waits and successful acquires | 4326912 |
| Loads | 85049773 |
| Failed observations | 80722861 |
| Delay calls | 19867183 |
| Immediate exits | 380194 |
| Exits above the threshold | 3295884 |
| Proxy fences | 2163456 |

The model caught twelve injected faults
including early exit, missed or duplicate
acquire, a missing proxy fence, a lost
delay and a trace that ends below the goal.

## Machine code

I compared all 64 kernel bodies against
PR 1145 on CUDA 12.8.93 and 13.4.92.
The same six kernels changed on both.
I checked 16 compiled loops per toolkit.
The forward success branch skips the retry
and reaches the same invalidation as the
successful fallthrough. The back edge
returns to the retry without invalidating.
Twelve exits lead to an async view fence.
Four lead to a barrier arrival. For each
loop the check rejected five mutations
of the loads, branches and invalidation.

Each build lost 16 static CCTL.IVALL sites.
The counts of strong GPU loads, GPU memory
barriers, async fences, sleeps and release
adds stayed equal. CUDA 13 lost 24 slots
and kept all kernels stack free. CUDA 12
lost eight slots and kept the previous
24, 48 and 56 byte frames. All six register
counts stayed fixed in both builds.

## Inherited coverage

I regenerated twelve host sources for the
layout, dirty range, mixed replay, tile
walk, addresses, dependency graph,
admission, D4 repack, paired reduction and
digest checks. They matched the previous
test inputs after normalizing paths. The
PR 1145 runs covered all 823680 sizes,
1290813 replay calls, 52730816 hidden
tiles and 512 digests on direct, D4 and
paired paths. This change touches only
the two device waits.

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
