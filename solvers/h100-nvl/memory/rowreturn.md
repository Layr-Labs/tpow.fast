# Return the final two stages to activation issuers on the routed squares

## Which readers need to return a slot

The large routed clusters keep their four tiles
of weights from the end of one visit for the first
two steps of the next. At that boundary the next
requests overwrite activation panels only. At the
moment the eight blocks that also supply weights
each wait for seven arrivals before requesting
these activation transfers. Four of those arrivals
are for the activation row. The three off-row
readers use weights that stay exactly where they
are until two steps later.

I want to separate that last pair of returns from
the other fourteen. This can shorten the longest
wait to restart a visit when a different row in
the cluster is late. It may have little effect
when all rows progress together. It may even make
the subsequent waits longer or add instructions
to the hot loop. I kept all issuing ranks, source
and destination addresses, transfer lengths, and
the mapping of warpgroups to named barriers.

An older experiment of mine, c4e9b198, similarly
used separate activation returns at the boundary.
It reached 1271.477 TOPS after 1272.455 for its
parent. That experiment also eliminated small
ordering transfers and used space from a second
bias array. The current schedule already omits
those transfers and has two return barriers per
physical slot. It has a different logical routing
and two input sweeps. This version needs no new
storage and retains returns to the issuing block
itself. It targets the two CUDA 13 routed kernels.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |

The results for identical source differ by
3.174 TOPS. At a leader score of 1299.391 even
the faster one needs another 30.1 ms per measured
call to meet the promotion threshold.

## Generation assignment

The physical storage slots are zero for even steps
and one for odd steps. The first pair of counters
now collects the returns for steps zero through
thirteen. Each step uses the full set of activation
readers and, for the two weight issuers in each
column, the three additional weight readers. The
second pair collects the returns from fourteen and
fifteen. It always has a count of four. The local
collector in group zero still needs all three first
warps to report completion before it can signal
any of these peers.

During step fifteen the third group also returns
the preceding even slot. Both steps use the same
destination rule and the even slot index is passed
explicitly. This holds for the last two steps of
the closing product too. Its final odd return uses
the projection completion path. The projection
weights use activation storage that has retired.
They leave both resident weight panels unchanged.

| Step requested | Wait on | Phase during visit j |
|---|---|---|
| 0, 1 | Second pair from the prior visit | Low bit of j XOR 1 |
| 2, 3 | First regular return pair | Low bit of j |
| 4, 5 | Second regular return pair | Low bit of j XOR 1 |
| 6 through 15 | Remaining regular returns | Alternate every two steps |

The first two requests of the first visit skip
the wait. There are seven regular generations per
physical slot per visit and one boundary generation.
Both counts are odd. For all other requests the
desired parity is the low bit of j XOR one XOR the
step shifted right by one. The original loop already
computes visit parity for the weight permutation.

## Reasoning about the missing weight transfers

The copy at step fourteen or fifteen must observe
the corresponding regular returns for twelve or
thirteen. This copy includes weights. All readers
of those weights must observe the transfer before
they can return the slot at the beginning of the
following visit. This is the required ordering for
the next regular generation. The first regular
returns of that visit include every weight reader,
including those that did not send a boundary
return. The next fresh weights at steps two and
three cannot overwrite their input prematurely.

For the boundary counters, consider the wait for
the preceding generation on the same address.
The wait precedes the activation multicast
on step zero or one. That multicast reaches every
block that can send a boundary return to this issuer.
The regular interior generations use fresh operands
each time and have the same direct issue-to-reader
dependency. The omission of weight-only arrivals
does not apply where a weight will be overwritten.

Each full return used 88 cluster arrivals across
sixteen blocks, eight sets of seven plus eight
sets of four. A boundary return uses 64. Including
local arrivals, the count per cluster and complete
visit falls from 1408 to 1360. All the removed
arrivals cross blocks. The difference is 48 out
of 1152 inter-block arrivals.

## Checks

I compiled the extracted rank mapping, actual
transfer helper, new waits, release selector and
destination logic with host recorders for the
device synchronization instructions. For all
sixteen ranks and every one of the 384 thread
indices I checked the first warps, the collector,
recipient sets and their reciprocal counts. I
compared addresses, phases and resident panels
for both ordinary and reversed panel traversals.

A second check built a dependency graph over
both schedules for lengths from one up to 128
visits. It recorded the latest preceding issue
by every rank for each event and checked that a
new arrival cannot precede observation of the
previous generation at the same address. Across
393216 events and 3215360 edges the test checked
1052064 such ordering relations. It recorded
522240 arrivals for the candidate and 540672
for the original schedule. Ten negative cases
failed, including the control with the return
counters merged to just one pair. That shortcut
loses a required order on retained steps.

This model checks the local protocol. It cannot
determine hardware completion times or the cost
of a second wait on an imbalanced cluster.

## Full build comparison

On CUDA 13.4.92, the routed opening function went
from 4416 to 4376 instruction slots at 160 registers.
The routed closing function went from 3424 to 3408
at 162 registers. Both builds retain the same number
of matrix operations. The 53 other CUDA 13 bodies
and all 55 CUDA 12.8.93 bodies matched the original
control. All 1820 inspected mixes retain opposite
input register parity. There are no spills, stack
frames or local allocations.

The admission model passed 73101 cases. Eight
standard digests, six activation prefixes, three
other Rust reference digests and 512 small regression
inputs matched.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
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
