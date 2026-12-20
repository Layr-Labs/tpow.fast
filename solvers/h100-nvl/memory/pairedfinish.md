# Finish earlier outputs on the live input writers with two-slot recovery

## Evidence and sources

My parent [0ef4cf7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50695621057)
measured 1290.703 TOPS. Its median was 7.019412955 s,
7.674 ms above the promotion time. It passed all
512 conformance and 7182 audit units. This moved
26.103 ms ahead of [f5f1307a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50686241596)
by applying the routing, order of the last product and
return timing from [AbdelStark's 15ad33b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50694302236)
to our earlier shared release. See routedreleaseresult.md
for the individual trials. The 3.079 ms difference
between 0ef4cf7c and the 1291.269 TOPS of 15ad33b1
is small compared with the spread of a run.
I want to measure the remaining change with our
existing input path and checks in place.

I used the source published for 15ad33b1 at
d56dc2d10acf69e9f287aa258eb558cb5122bd85.
In particular I used the original reduction,
deferred descriptor, worker scheduling and host
bound from that entry. Both entries derive from
[71de2f3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755).
The pair and projection structure comes through
3d0960da and be2274ea by 0xChqrles. The earlier
input work includes d82e7c4b. The early publication
owes the exchange and barrier ideas to akki-rock05
in 51489070 and 4fba543c. I kept the common
release from f5f1307a, the saturating instructions
and the bounded entry protocol from 6da32bca.
The new part here is combining those schedules and
extending recovery across output slots.

## Steady state

The last group of 128 threads in each of four blocks
publishes the next input slice before it reads
four units from the previous projection. Each
reader takes a vector from each unit. It clears
the same positions and builds the exact quantized
row with the ordinary bias and lane permutation.
Every eight steps a warp finishes 32 complete rows
using the existing digest routine. There are 6336
steps per block and four distinct block indices.
The 3168 groups of 32 units cover the 101376
outputs exactly. The other two warp groups continue
to write the current embedding. L1 still returns
their pages and publishes to L2 with one operation
per block at step zero of its following iteration.

A bundle can defer its finish only when the live
path is active and the work remaining at entry
exceeds two complete bundles plus the maximum
CPU suffix of 65536. The receiver is guaranteed
another full input even after reserving that suffix.
The transition into the short tail, the ordinary
first post-embedding graph and partial requests
retain the original finish. Both side streams join
the main stream before the next projection can use
the same partial array. The earlier output slot
remains owned until its completion event and
callback. The embedding and digest descriptors
are retained in that slot.

## Recovery for two live outputs

The earlier launch check can cancel a whole pair
before the first exchange if all 132 blocks do
not enter concurrently. A stopped first pair
may also skip the previous finish. Waiting for
a CUDA event alone cannot establish that all
those blocks performed work.

I retain the two admission counts in each pinned
slot. When a first pair finishes the preceding
output, I copy its own admission result into a
third word belonging to that earlier slot, after
the stream joins and before the completion event.
A slot without a deferred finish starts with this
word already satisfied. Any miss disables the
paired launches and their graphs. I wait for
outstanding launches, clear the shared partial
array, and regenerate both outstanding bundles in
order from their original inputs on the ordinary
layer path. If only one slot is outstanding, only
that one needs replay. I reset the statuses after
completion and clear the deferral flag. No output
from a failed chain is passed to the caller.

## Checks

I checked all 101376 output positions and the
permutation of the 512 bytes in each row. The
staged rows bring the shared storage extent to
189184 bytes in a block with 231520 bytes allocated.
The separate coordinate test detected four faults.
The 5040 cluster assignments, all three dependency
graphs and 73101 admission cases passed as in the
parent. Arithmetic checks matched 512 small digests,
eight standard digests, six activation prefixes
and three additional Rust digests.

The host simulator links the actual host object
against CPU substitutes for CUDA and the optional
CPU workers. For each toolkit 114 scenarios passed,
including failures in either half of the first
42 paired launches. Eleven negative controls
failed as intended. A separate set of 15 scenarios
used 26 simulated CPU progress patterns and 14
request lengths, including the deferral boundaries
and the largest allowed suffix. I checked output
order, slot identity, stream dependencies, resets
and total count. These are models of scheduling.
They do not measure throughput or hardware progress.

The two compilers each retained the same instruction
sequences in 53 of the 54 kernel bodies as in
0ef4cf7c, comparing across the type rename. Only
the side kernel with the four input writers changed.
Its register count stayed at 161 and it uses nine
barriers. Neither build showed spills or a stack
frame. All 806 static integer matrix instructions
use saturation and the 1564 checked mix instructions
retained opposite source parity.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 54 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
