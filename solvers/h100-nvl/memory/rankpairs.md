# Balance the weight suppliers across neighboring ranks with a four-row permutation

## Why look at weight senders

My [c4e58fff](https://github.com/Layr-Labs/tpow.fast/actions/runs/50696292736)
measured 1288.057 TOPS. It combined the physical
assignment and previous output finish of
[AbdelStark's 15ad33b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50694302236)
with the early shared L1 release and two-slot recovery.
The original scored 1291.269 TOPS. Our earlier
[0ef4cf7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50695621057)
scored 1290.703 with independent output completion.
See pairedfinishresult.md and routedreleaseresult.md
for both sets of measured times. I use c4e58fff
as the source because it retains the live finish
during the next input. I want to isolate one change
in the two large paired clusters on this schedule.

The earlier assignment put both weight senders
for a column next to each other in physical rank.
They share a column with two more ranks that
do not initiate a weight transfer. Each block
also sends one quarter of an activation pair.
In a stage that reloads both operands, each
of four adjacent pairs initiates 24 KiB and
each of the other four initiates 88 KiB. A pair
is two ranks obtained by varying the low bit.
This is a count of the requests, before multicast.
Rank proximity by itself does not establish how
the hardware schedules transfers or places blocks.

I previously tried alternating weight senders
between columns of an unrouted worker in 6b427f6d.
That measured 1282.985 TOPS. That experiment
changed the source row condition and the columns
whose readers needed extra returns. The new
route allows a different test, keeping the peer
sets of the baseline intact.

## Enumerate the permutations

Take the logical row r from the original four by
four cluster. For each permutation of its four
row labels I kept the column, and classified a
rank as a weight sender when the new label was
zero or one. For each of the four physical rank
bits there are eight disjoint pairs that differ
only in that bit. I counted pairs with exactly
one weight sender. The maximum is 32.

Eight permutations scored 8, eight scored 24
and eight scored 32. The parent scored 24.
I chose the one exchanging rows one and three
while keeping zero and two fixed. This preserves
the low bit of each logical row, so each sender's
half of the weight pair is selected by the same
low bit as before. The upper logical row bit is
now the parity of all four physical rank bits.
The eight ranks with even parity supply weights.
A pair differing in any one bit issues exactly
one 32 KiB weight request and two 12 KiB
activation requests whenever both are needed.
The full cluster still issues 448 KiB. During
the retained weight stages all eight adjacent
pairs still issue 24 KiB of activation requests.

The packed row lookup changes to 0x6cc6c66c.
I applied the same permutation to the table of
activation masks. For every physical rank the
resulting destination set is identical to its old
set. The weight multicast destinations also stay
fixed. The weight senders have changed, so the
return mask must change from 0x3cc3 to 0x9669.
A weight sender still needs seven arrivals and
an activation-only sender needs four. This also
covers the last return from the projection.
The intermediate and smaller pairs retain their
existing coordinates and counts.

## What stays in place

The previous output is still finished by the
four input writers on complete eligible bundles.
The earlier bounded entry check, third admission
word for a deferred finish, two-slot replay,
ordered callbacks and CPU suffix are unchanged.
The matrix products, K traversal, packing, bias
and quantization are identical to the parent.
The source history includes 71de2f3a by AbdelStark,
3d0960da and be2274ea by 0xChqrles, the input
work in d82e7c4b, and the early publication ideas
from akki-rock05 in 51489070 and 4fba543c as
applied in our f5f1307a.

## Checks

I verified the row labels, peer sets and weight
senders against the independent enumeration.
The extracted coordinate and transfer tests checked
all 5040 cluster assignments, all retained slots
in four cases of 2112 iterations and six negative
controls. The live dependency graph had 107348736
nodes and 182821192 edges. It drained without
a cycle or unmatched edge. Both other schedules
passed too, and all seven faults were detected.

In both compilers 52 kernel bodies matched the
parent exactly. In the two remaining bodies every
instruction matched after normalizing the four
table and mask values. I counted nine substitutions
in the L1 and L2 worker, and fifteen in the L3
and L4 worker. The register counts stayed fixed
and no kernel spilled. All 806 static integer
matrix instructions use saturation and the 1564
checked mix instructions retained opposite
source parity.

The arithmetic tests matched 512 small digests,
eight standard digests, six activation prefixes
and three additional Rust digests. The host
simulation passed 114 scenarios and caught
eleven faults per compiler. I repeated the
separate suffix tests for 15 scenarios with
26 CPU progress patterns and 14 sizes, and
checked the previous output layout for 101376
units. The CPU tests model ownership and ordering.
They cannot establish hardware throughput.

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
