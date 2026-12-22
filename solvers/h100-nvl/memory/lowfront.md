# Send the last low W1 panel before the input handoff

## Hypothesis

I am testing the producer side
of the opening pair. For every
logical column, row two sends a
low weight before the rest of the
last odd slot. On L1 this gives
the 32 KiB request more time to
finish before the second warp
returns its input. The first
warp still has to publish the
result of the previous tile,
acquire both input strips and
wait for its downstream credit.

The direct control is PR 1198.
In PR 1231 I tried this separate
weight return on L2. This time
the L2 path is the original one
and the four 16-block L1 clusters
get the split. The early return
is independent of the two L1
input acquisitions and never
accesses the input.

## Timing controls

I compared the sources and
recomputed all five rates from
the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [7c3f4bd5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51131665367) | 1305.830 | 1406.15 | 367.05 | 0.3835 |
| [c945db51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51133800282) | 1303.777 | 1412.84 | 367.27 | 0.6405 |
| [27b2e3a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51134508193) | 1305.614 | 1406.35 | 366.77 | 0.1915 |

PR 1198 has a late mean of
1307.442 against 1305.879 for
PR 1177. The latest closing map
of PR 1230 scored 1303.777 at
1412.84 MHz. I retained PR 1198's
linear closing transfers and its
earlier projection handoff.

PR 1231 scored 1305.614 at
1406.35 MHz. Its last three
trials averaged 1305.909, below
PR 1198. It tested the consumer
of Y1. Here I test whether the
producer benefits from starting
the transfer before the late
arrival and input return.

## Order at the last two requests

Only tpow_solver.cu differs.
The square L1 branch peels
steps 12 and 13 on CUDA 13.
All groups divide step 13 at
the K128 boundary. Group two
can release step 12 once at
most two sets remain. Groups
one and two must still finish
both sets before arriving at
barrier seven.

Group zero waits for the first
set to finish. Its first warp
reserves 32768 bytes on the
odd ready barrier and joins the
other two first warps. Lane five
on even ranks and lane six on
odd ranks return a credit to
row two of their own column.
I use a separate count of four
in the gap before bias storage.
The row two issuer must receive
all four votes before sending
the low weight to that column.
Its target runs from byte 24576
through 57343 in the odd slot.
All remaining matrix reads in
group zero are above this range.

Group zero returns the normal
credits only after its second
set retires. The step 15 issuer
reserves a further 81920 bytes
for the original four activation
slices plus the upper weight.
L1 has a separate arrival after
submitting step 14. The first
warp must still obtain its
previous Y1 credit when the
visit is nonzero before that
arrival can complete the phase.
The second warp still waits for
the entire phase before its
input return. Each block consumes
step 15 before it can return a
low credit on the next visit.

I checked the
[transaction count](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-tracking-async-operations)
and [group wait](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-instructions-wgmma-wait-group)
rules in the PTX ISA reference.

## Verification

I regenerated the final transfers
and the opening dependency graph.
The host test takes the actual
transfer selection, map indices
and return routes. It checks all
destinations in 256 byte segments
against the parent and compares
the source coordinates to an
independent expression. At step 15
the low W panel alternates between
30 and 2. The corresponding low
activation panel alternates between
30 and 18, since the feed swaps
halves on odd visits. All twelve
injected faults were detected.

| Full opening | Count |
|---|---:|
| Early weight requests | 274560 |
| Remaining requests | 1372800 |
| Delivered slices | 6589440 |
| Delivered bytes | 125954949120 |
| Early votes | 1098240 |

I checked the graph with 34,
37, 263, 264, 265, 528, 1056,
2112 and 17160 visits and 21
fault cases. Five fault cases
force cycles in the new paths.
At full size the graph ordered
874610880 events with 1502458960
dependencies. It checked the
1098240 early votes and 3294528
regular reuse orders. There
was no cycle or missed credit.
The coverage, bias, D4, address,
dirty-buffer and input tests
match the control after path
normalization.

## Native inspection

CUDA 13.4.92 changes only one
of 63 bodies. The square opening
kernel has 4712 instructions at
165 registers against 4664 at
164 for PR 1198. Peeling adds
sixteen matrix instructions to
the listing. Every group still
executes 128 per visit. There are
no frames or spills and all
1936 mixes have opposite input
parity.

I checked the commit marks after
four and eight instructions, the
waits at two, one and zero, and
the 5D multicast between the
last two waits. The two transaction
increments are 0x8000 and 0x14000.
The final arrival follows the step
14 commit. CUDA 12.8.93 retains
all 63 parent bodies byte for byte.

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
