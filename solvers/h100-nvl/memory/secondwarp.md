# Issue the regular opening weight multicast from a second warp

## Hypothesis

Each active weight rank normally
issues a 12 KiB activation copy
and then a 32 KiB weight copy
from a single elected lane. The
five weight coordinates depend on
the panel, column and placement.
The activation uses its own pair
of coordinates. These two address
calculations can run in parallel.
The question is whether overlap
offsets the extra wait on the
empty barrier and the larger loop.

## Comparisons

I recomputed all five official
rates and checked the sources
on the H100 NVL 400 W track,
CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [27b2e3a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51134508193) | 1305.614 | 1406.35 | 366.77 | 0.1915 |
| [62b09176](https://github.com/Layr-Labs/tpow.fast/actions/runs/51135237996) | 1305.750 | 1405.14 | 366.34 | 0.1626 |
| [30f4f1af](https://github.com/Layr-Labs/tpow.fast/actions/runs/51136733689) | 1305.538 | 1408.18 | 367.24 | 0.3660 |
| [cd6ac717](https://github.com/Layr-Labs/tpow.fast/actions/runs/51138221815) | 1305.678 | 1409.19 | 366.70 | 0.3300 |

PR 1198 is my direct control. Its
last three trials averaged 1307.442.
PR 1209 averaged 1307.292 on the
same comparison. I used the original
two sources on the closing layer
and the earlier release at barrier
ten from PR 1198.

In PR 1231 and PR 1234 I tried
moving one opening transfer
forward by splitting the lifetime
of a buffer. Those tests averaged
1305.909 and 1305.867 on the last
three trials. The table in PR 1236
cut the square listing by 296
instructions. It also trailed its
control with 1306.167 on the last
three. I restored the original
buffer lifetime and coordinates.

## Schedule

Only tpow_solver.cu differs.
On CUDA 13 the change applies
to the 4 by 4 opening kernel.
The set of participating ranks,
empty counts, cache hints and
transfer shapes are unchanged.

The first warp still reserves
all bytes, fetches the bias when
needed and sends the activation.
On steps two through fifteen an
elected lane in warp one handles
the weight copy. On ranks that
do not send a weight this lane
immediately returns. Steps zero
and one retain the original issuer,
including both first-strip waits
and the cross-visit lookahead.

Every weight sender belongs to
its own row and column union.
Both issuers on that rank wait
for the same seven returns with
the same parity. This includes
the local return after all three
groups are done reading. The next
use of the same empty phase needs
both copies to finish and be read.
The helper posts before its warp
consumes the preceding step. The
late return of the input from
warp one stays after that work.

Weight data may arrive before
the activation issuer announces
the bytes, as with the remote
copies in the original protocol.
The initial pending arrival keeps
the phase open in that interval.
On the final L1 step the original
issuer still adjusts the byte
count separately before its late
arrival. I checked the signed
transaction range in the
[NVIDIA PTX specification](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-contents).

## Checks

I replayed all 5040 orderings of
the six copy completions and the
regular reservation, 40320 with
the extra bias copy and 20160
with the separate final arrival
after its reservation. The largest
absolute transaction balance was
115712. Every phase completed
exactly on its last event. The
test detected twelve injected
errors in lengths and counts.

I extracted the issue conditions
and request expressions from the
source and tested the two roles
on all sixteen ranks. This covered
visits zero through 511 and visit
17159 with varied elected lanes.
The replay counted 919296 byte
announcements, 402192 helper
issues and 1321712 packets. The
recipients got 97916141568 bytes.
It detected twelve injected errors.

I extended the opening dependency
graph with each helper's seven
incoming returns and four outgoing
deliveries. I checked 34, 37,
263, 264, 265, 528, 1056, 2112
and 17160 visits and 21 negative
tests at 264. At full length the
graph has 13453440 helper issues,
886691520 events and 1630129360
dependencies. It had no cycle or
mismatched reuse. The coverage,
bias, dirty-buffer and progress
checks also matched the control.

## Native code

I screened different guards for
the second lane, including the
combination with PR 1236. The
selected guard compiles to 4872
instructions in the affected body
on CUDA 13.4.92, up from 4664.
It uses 166 registers, up from 164.
The combined coordinate table
version uses 4576 instructions
and 166 registers. I kept the
single change to isolate the test.

The other 62 device bodies match
PR 1198. All 1936 mixes retain
opposite parity. There are 1190
plain matrix instructions, no
frames and no spills. On CUDA
12.8.93 all 63 bodies match PR
1198 including its two existing
frames of 24 and 56 bytes.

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
