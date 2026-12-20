# Let thread 128 check the previous reader before slot reuse

## The two jobs of the elected lane

I started from all twelve files in 66d5e713,
which reached 1272.455 TOPS, and changed only
layer_flow.cuh. The 1272.659 TOPS of a08f90e7
tested a different initial value. The interval
between those scores is too small to justify
changing the word during a scheduling experiment.
I retained the parent word, the visit counts
2049 and 2016, the two retained refreshes of
8c9ed119 and the late projection split of 114c2f42.
The single startup read uses the earlier region
from fd36bad4.

At a visit boundary each layer hands off a tile
row to the next one. In 69e0378f I changed the
reader to let thread 128 return the completed
input after the final stage arrived, leaving warp
zero to manage the first request of the next row.
That run measured 1271.379 TOPS. The writer also
has two jobs. Its issuer loads the next panels.
Then, before storing the current output into a
reused slot, it checks that the reader has finished
using the old version. In f98387f9, influenced by
04e7c838 and 712f5c3b, I reduced the polling rate
of some producers when that count was missing.
It reached 1272.020 TOPS. I retained the original
polling instructions here.

## The new assignment

For both full pairs make thread 128 of the
fixed-column writer do the check. It is the first
lane of warp four, in the second warpgroup of the
block. The elected lane of warp zero still starts
every transfer. This tests whether the load of the
reuse count and its acquire cost can overlap more
of the work that precedes the final input request.
The polling condition, retry bounds, wait point
and the value being tested all stay the same.
A valid row has sixteen contributions. The first
two visits need no wait. The checking thread never
makes a remote transfer or updates the posted
count as part of this check.

There are 64 fixed-column writers and two sweeping
writers per pair. In the first pair all 64 fixed
writers use the 4 by 4 kernel. In the second pair
48 use that kernel, eight use the 4 by 2 middle
kernel and eight use the 1 by 2 side kernel. The
new assignment covers 120 blocks in all. This
changes who checks 245640 reuse positions in a
full bundle. The side kernels retain the original
election, including the two writers which sweep
the sixteen column positions in eight visits.
All the readers retain their earlier handoffs.

## Ordering of the check and the drain path

The transfer for stage fourteen has been issued
by the time warp zero finishes step thirteen.
All groups release slot one for step thirteen
before warp zero can refill it at step fifteen.
The first warp of each of the other groups arrives
at named barrier seven. Warp zero synchronizes at
the same barrier, giving 96 participating threads.
The checking thread in warp four performs the
acquire or writes the shared drain offset before
that arrival. This is the same local gate used
to retire a slot in the earlier 14967c23 work.

Warp zero cannot pass the gate until that warp
has arrived. It requests step fifteen in the
next iteration. That request includes its local
arrival on ready slot one. Every warp waits for
the resulting phase before completing the matrix
work and storing the output. This orders the
reuse check with respect to the stores of every
group. In particular a failed wait switches the
writer to private scratch in time for the output
address calculation. It cannot post an incomplete
generation. Retry still replays the bundle through
the independent path. The row release by the reader
and both projection barriers are unchanged.

## Dependency and fault checks

The CPU graph explicitly connects the return
count to the release of group one on the changed
paths and to the release of group zero elsewhere.
For every reuse I separately walked the edges
through the collection point, warp zero's next
iteration, its request, receipt of the transfer
and the three group waits. I used the original
assignment on the small clusters. The two full
graphs each drained 103876608 vertices. They
had 177683420 and 178497948 edges respectively.
Each checked 131508 reuse visits and 131640
publications and returns. Seven altered small
graphs check the effects of different timings,
lost or duplicate signals and circular dependencies.

A second queue model ran 1080 schedules including
1048 with recovery. It tried early and late reader
returns, checked the state of each live column and
rejected all six fault injections. I checked the
source addresses for the 540672 tiles, 8650752
K requests, 1073272 retained panel pairs and
33792 counters. The independent replay exercised
17024 tiles, 53552873472 scalar hidden products,
13074432 quantized bytes, 104595456 projection
products and 25536 outputs. It detected all fifteen
mutations. The projection checks also covered
830472192 writes.

## Compilation

I built ten CUDA 13.4 probes to check register
pressure while varying the lane and point of the
wait. The selected case keeps step thirteen.
Both full builds have 41 bodies, of which 36 are
identical to the parent. There are also minor
instruction changes in the two 1 by 2 kernels
despite their unchanged source predicate after
constant folding. In both builds I traced the
register for the thread index to the comparison
with 128. For the reuse sites in each of the three
affected writer kernels I checked the branch past
the poll, the distance and count comparisons, the
two load and invalidate pairs, the retry exchange
and the conditional store on failure.

There are no spills. The paired bodies have 320
static large matrix instructions. All 1280 operand
parities and 640 held accumulator destinations pass.
Both host builds pass 19 scheduling cases each and
the CPU replay matches 512 reference digests.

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
