# Return activations separately when the next visit keeps the weights

## The reason for a second pair of barriers

I began with 66d5e713 at 1272.455 TOPS, retaining
the ordinary register source and the return from
thread 128. This version only changes flow.cuh and
layer_flow.cuh. The larger clusters use two fixed
weight senders in each column, inherited from
8c9ed119 and influenced by 3d0960da by 0xChqrles.
The different counts for the two kinds of senders
also draw on a0e44d7f by AbdelStark. The earlier
experiments in lastweights.md and linehandoff.md
used other cluster shapes or transfer assignments.

In 66d5e713 the two fixed senders each refresh
128 bytes at the beginning of a later visit even
though the weights are already in shared memory.
That transfer carries an ordering dependency.
A receiving block must observe that the sender
has consumed the previous return before adding
another arrival on the same slot. Merely deleting
the refresh would lose this dependency for a
reader in a different row. Here the last return
of the previous visit goes to a different barrier
and includes only the activation readers.

## Data and barrier lifetime

The last two K steps of one visit and the first
two of the next need the same two pairs of weight
panels. Odd visits reverse the pairs using XOR 14.
The fixed blocks do not change output columns or
bias bank, and the final projection uses retired
activation storage. It leaves both weight halves
in place. On the first visit both operands still
come from their full global sources.

Each stage has a regular empty barrier and an
extra barrier for the last use of the activation
in a visit. Only the four-row clusters use the
new pair. They always select bias bank zero, so
the first sixteen bytes of their unused second
1024-byte bank can hold two aligned barriers.
Both are initialized before the cluster rendezvous.
Neither the projection barrier nor the state word
nor the four starting words move. The two-block
clusters retain their two bias banks and their
original transfer and release paths.

A normal return follows the existing gate for
the three warpgroups. Every remote activation
reader sends one notification to the sender in
its row and every remote weight reader notifies
each active weight sender in its column. There
are N minus one row arrivals plus three column
arrivals for a weight sender. The last two steps
use the same local gate but only the N minus one
row arrivals. They go to the second pair of
barriers. This also applies to the delayed release
of the even slot by the third warpgroup. The
projection waits until the shared input has
retired before returning the odd slot.

The first two requests of a later visit wait on
the activation barriers. The regular barriers
were last consumed by the requests at steps 14
and 15 of the previous visit. Those requests
issued the full weights now in use. Every remote
weight reader has therefore observed the required
copy before the next regular return. Steps 2 and
3 must obtain all these regular returns before
they can replace those weights. Activation-only
copies still contribute to the normal ready-byte
count. The two weight halves contribute zero
bytes on retained steps.

Each slot gets seven regular returns and one
activation return per complete visit, subject
to the omitted final odd return. Both counts
are odd. At a wait, the desired phase is bit
zero of one XOR the visit number XOR the step
number shifted right once. The first two steps
of visit zero skip the wait. The first activation
wait of visit one uses phase zero. The first
regular wait of visit one uses phase one.

## Counts and tests

Per 16-block cluster this removes 32768 small
transfers and 4194304 requested bytes. The two
versions request 786816 and 754048 transfers
respectively. The number of remote returns falls
from 2360376 to 2262048, a reduction of 98328.
There are 4097 final step returns across the
2049 visits after omitting the last odd step.
Each of these saves 24 column notifications.
The middle cluster removes 16384 transfers and
49164 notifications. With seven large clusters
and one middle cluster this is 245760 fewer
transfers in each exchange. The four changed
kernel bodies also grew. In the 13.4.92 build
they added 40, 56, 80 and 128 static instructions.
I want to know whether the shorter transfer
schedule offsets that cost.

I built 24 variants of the choice of phase,
address and peer mask. In the selected version
I checked both slots of each kind, all phases
and every reader and source. The remote proof
followed 98304 retained weight dependencies
per square cluster. Nine broken cases failed.
The queue replay covered 1080 schedules including
1048 forced recoveries. The two graphs drained
103876608 vertices apiece with 176208860 and
177023388 edges. Their 131640 global publications
and returns in each exchange were unchanged.

The independent replay checked 540672 hidden
tiles and 8650752 K requests. The sampled
arithmetic covered 53552873472 scalar hidden
products, 13074432 quantized bytes, 104595456
projection products and 25536 outputs. Fifteen
mutations failed. Both toolkits kept 37 of the
41 kernel bodies identical to 66d5e713. There
are no paired serialization diagnostics or
spills. The six old fallback C7519 diagnostics
in 12.8.93 are unchanged. The nineteen host
dispatch and recovery checks passed per build.

## Earlier contributions

The rolling activation pages follow 6c767729.
The 98d1375c study and 1c7edbf3 tested earlier layer
splits. The two fixed senders on both paired grids
also build on the scheduling work in 3d0960da. This
version does not use any placement delays. The two
retained refreshes per column use the ordering method
we applied to a different assignment in 520e8e06.
The reduced returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The selector adapts the
f765239c event search. Earlier selection tests were in
22bb1e48, ce089314 and f70e021d. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the L1 prefetch and projection weight staging.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate reference CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 41 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
