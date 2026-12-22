# Issue the second L2 input transfer after four output stores

## Hypothesis

There are two shared stages. At a
turn, the last two weights remain
in place and the two inputs change.
Warp zero already requests the
first new input before finishing
step fifteen. It can ask for the
second before finishing conversion.

An earlier prepost before any
conversion lost at least 0.6
percent in the frontier.md screen.
A slow peer may hold the required
credit. I kept half the conversion
ahead of that wait and put the
other half after the new request.
This test targets just the three
square clusters that read Y1 in
the two-sweep opening.

## Official controls

I recomputed all five official
rates on the 400 W H100 NVL with
driver 595.112.07 and CUDA 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [06b89e20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51102222603) | 1306.873 | 1410.20 | 366.10 | 0.5507 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [ec4d2d33](https://github.com/Layr-Labs/tpow.fast/actions/runs/51156537804) | 1306.551 | 1409.59 | 366.54 | 0.3195 |
| [b20a3800](https://github.com/Layr-Labs/tpow.fast/actions/runs/51157266788) | 1306.735 | 1410.41 | 366.89 | 0.1602 |
| [a09a87ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51158009337) | 1305.346 | 1407.16 | 367.01 | 0.2643 |

My PR 1201 put a request halfway
through the projection reductions.
It averaged 1306.469 in its last
three trials against 1307.442 for
my PR 1198. Here the consumer is
L2. It has no projection, no W5
read of the second stage and no
reduction traffic. I kept PR 1198
unchanged for both closing layers.

PR 1258 by toufic0710 averaged
1306.791 on the last three trials
with a different counter retry.
My PR 1259 averaged 1305.721 with
the output address moved earlier.
I restored both original loops
and the original store arithmetic.

## Order

Only tpow_solver.cu differs.
The change is active for CUDA 13
in the square L2 specialization.
The initial issuer sends requests
zero and one after checking that
there is work. At step zero it
waits for its operand as before.
Steps one through fourteen still
request their successors.

At fourteen the issuer acquires
the following Y1 epoch if another
visit exists. At fifteen it asks
for the next step zero, waits for
the current step fifteen and runs
its final product. All three groups
retire the second slot before the
usual collector returns the credit.

Warp zero now calls the same copy
routine after four of its eight
output stores. It still waits for
all remote returns on the second
slot. The new input transfer can
overlap four more stores. The
condition excludes the last visit.
All requests use the same elected
warp and retain their original
order. I left L1, the narrower
clusters, Y1 publication and the
reader return point unchanged.

## Address replay

I extracted the request conditions,
panel order, empty phase, tensor
address and destination mask into
a checked host program. I compared
the input offset with an independent
calculation using the row pair,
the parity of the visit, the panel
number and the 12 KiB slice.

Even turns map step one to panels
two and three. Odd turns map it to
thirty and thirty-one. Those are
the panels left by step fifteen
of the preceding visit. Each
continuing step one receives
49152 bytes, all activation data.

I tested all 48 ranks with zero,
one, two, three, 34, 264, 17159
and 17160 visits. This checked
26590464 input requests, 106361856
destinations and 26589792 empty
waits. The callback ran 1661568
times. The test caught all twelve
injected faults, including a bad
parity, a missing retained slot,
a repeated send and a bad column.

## Dependency check

I extended my graph of the opening
pair with the two portions of the
issuer's conversion. The initial
second request follows the first.
Every later one follows the first
half of conversion and all required
returns. Its completion still gates
all three groups at the next step
one. The issuer enters its next
step zero after the second half
of conversion.

The full opening graph ordered
874885440 events and 1498065856
dependencies at 17160 visits.
I also ran 34, 65, 127, 264, 511,
515 and 1056 visits. The 264-visit
screen detected 32 injected faults
across the opening and closing
checks. Two new ones reverse a
request edge or a collection edge.

I regenerated coverage, dirty
buffer, walk, address, D4, host
schedule, credit and bias tests.
They match their prior controls
after path normalization and
separate testing of the callback
and initial-visit condition.

## Native code

I tested the ordinary issue
function with the new callback
after either four or six stores.
Both gave 4720 slots in the
CUDA 13.4.92 square opening.
The compiler emitted a conditional
5D weight load inside the callback
even though that path is never
taken. I passed the existing reuse
fact directly to the copy routine.

The selected version uses 4680
slots and 168 registers against
4664 and 164 in PR 1198. Using
zero-based instruction positions,
the fourth store is at 1883,
the empty check at 1927, the
arrival at 1938, the 2D multicast
at 1959 and the fifth store at
2103. There is no 5D load in
that interval. A comparison in
the L1 producer put the copy
at 4182. I chose L2 to avoid
changing the Y1 publisher.

The revised initial predicate
also changed instruction selection
in five other opening bodies.
Their sizes and registers stayed
the same on CUDA 13. All other
57 bodies match PR 1198 exactly.
The build has 1190 plain matrix
instructions, all 1936 counted
mixes at opposite source parity
and no frames or spills.

CUDA 12.8.93 keeps the original
request order in all bodies.
The same six opening bodies were
rescheduled. The two existing
frames remain 24 and 56 bytes.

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
