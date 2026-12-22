# Collect opening returns in warpgroup one on ranks with a local vote

## Hypothesis

The first warp of the first group
both gathers the three completion
signals and starts the next
transfer. On a rank that sends
weights, seven readers must return
credits before that transfer.
The local block is one of them.
If another group gathers and
sends the credits, warp zero can
move directly to the refill wait
while the other group finishes
the notifications.

## Comparisons

I checked sources and recomputed
all five rates from official runs
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [27b2e3a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51134508193) | 1305.614 | 1406.35 | 366.77 | 0.1915 |
| [30f4f1af](https://github.com/Layr-Labs/tpow.fast/actions/runs/51136733689) | 1305.538 | 1408.18 | 367.24 | 0.3660 |
| [03b831dd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51140547948) | 1304.886 | 1410.00 | 367.35 | 0.2084 |
| [48b34c03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51141959029) | 1306.105 | 1411.62 | 365.92 | 0.4958 |
| [9124881e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51143400193) | 1304.033 | 1410.20 | 367.42 | 0.2357 |

My PR 1198 is the control. Its last
three trials averaged 1307.442.
PR 1238 split the work of issuing
the activation and weight requests.
It averaged 1305.156 on the last
three. I retained the original
single issuer and its one wait.
Neither the earlier opening
transfers in PRs 1231 and 1234
nor the changes to the three-way
closing schedule in PRs 1239
and 1241 improved on their controls.

## Scope

Only tpow_solver.cu differs. This
changes the 4 by 4 opening kernel
on CUDA 13. The ordinary return
function now takes an optional
collector offset. Its default of
zero retains the original behavior.
I set it to 128 on steps zero
through thirteen when the high row
bit of the rank equals the slot.
That is precisely the set which
waits for its own return. Steps
fourteen and fifteen, the partial
routes, and both closing layers
use the original collector.

The low seven thread bits remain
unchanged. The first warp of each
group arrives at gate six or seven
just as before. Exclusive or with
128 exchanges the roles of the
first two groups. Threads 128 to
159 wait for all 96 participants
and the other two warps arrive.
The same five relative lanes send
their remote votes. The mapped
addresses only use the low three
bits of the thread index.

The last group still retires an
even slot while handling the next
odd step. Its first return uses
the even slot's collector and gate.
The second uses the odd slot's.
The pair at the end of each visit
keeps the original order entirely.

## Dependency check

On active ranks the collector
cannot send a local notification
until all three groups have joined.
That notification is one of seven
prerequisites of the next refill.
On inactive ranks three other
blocks vote. Those ranks must keep
the local ordering through the
collector, so the first group
continues to wait at the gate.

I changed the opening graph to
make the collector's exit depend
on the join of the three groups.
The original group can continue
after arriving. I checked every
edge from the seven readers to
the next issue, including the
local vote and the subsequent
delivery to all three groups.

I tested 34, 37, 263, 264, 265,
528, 1056, 2112 and 17160 visits
with 21 negative tests at 264.
The largest graph contains
13453440 moved collections,
873238080 events and 1495594960
dependencies. There was no cycle
or reuse mismatch.

In a separate replay I extracted
the conditions for choosing the
collector and the sending lanes.
I checked 6881280 thread decisions
across all 112 square ranks on
ten visits including 17159.
The count of 89600 notifications
includes 8960 self returns.
The new collector handles 7840
of those local votes. I checked
the original release offset and
barrier parity across the visit
boundary. All twelve injected
errors were caught in each of
three builds.

## Native alternatives

I also considered assigning just
the odd collections to the middle
group or the even collections to
the last group. All use 164
registers in the square opening
body. Static instructions on
CUDA 13.4.92 were as follows.

| Collector choice | Instructions |
|---|---:|
| Original | 4664 |
| Odd steps to the middle group | 4672 |
| Even steps to the last group | 4728 |
| Both to the middle group | 4760 |

I selected the version that
exposes both opportunities and
keeps the delayed retirements in
the last group as arrivals only.
The other 62 device bodies match
PR 1198 byte for byte. All 1936
mixes preserve opposite parity
with 1190 plain matrix instructions
and no frames or spills. On CUDA
12.8.93 all 63 bodies match PR
1198 including the existing 24
and 56 byte frames. The coverage,
bias, credit, D4, dirty-buffer
and progress checks agree with
the parent.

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
