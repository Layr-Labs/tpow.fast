# Share the L1 output release with the input producers

## Why reuse a publication

The immediate parent is our [edb2db62](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679383838)
worker at 1277.871 TOPS. It uses two input publications
per 192 rows. The earlier [0ad2626e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50678771017)
reached 1280.090 TOPS with four independent input
publications. Both implementations reserve the last
four side blocks for the input on later full bundles,
following [71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755).
The new question is whether recycling the input buffer
can share an existing release operation. I used the
two-publication worker here to keep the input schedule
close to the one in the public comparison.

I read the [51489070 note by akki-rock05](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679044522).
It proposed using the previous L1 output release as
the signal to the embedding blocks that their input
can be reused, with that release at step zero. It
scored 1284.618 TOPS. The proposed test differs in
both the block notification and its earlier control.
Our L1 writer has already joined the warps with a
split CTA barrier since 5da2634a. It publishes only
one signal instead of three per block. Also 69e0378f
already moved the separate last-stage input return
off the TMA issuer and the live version had been
waiting for the next input at stage 14. Removing
this extra release may still simplify the other
group's final stage, but changes the time at which
the embedding producer can advance.

## Counter ownership

There are 2112 groups of 768 rows in a live opening
bundle. Each group consumes four contiguous regions
of 192 rows. For each of those 8448 regions, 16 L1
blocks read their activation fragments and produce
different output columns. The eight activation slots
are reused after two visits. Previously the input
producers waited on a counter with 16 increments by
thread 128 of the L1 blocks. Thread zero independently
announced the previous output to L2. This was done
inside the first stage pair of the following visit.

The new worker removes the L1 input return from the
final activation wait. The producer's acquire instead
checks the counter that every L1 block already updates
for L2. In continuous iterations that update moves from
stage one to stage zero. The final update after the
loop stays in place. The number of release increments
saved per eligible opening pair is 64 times 2112, or
135168. The same 16 releases cover the input and the
output because a block cannot publish its completed
output without having obtained all its input first.

Specifically, each of the three computing groups has
to observe the final incoming stage, issue its two
panel operations, retire and store. They then reach
their new visit. The publishing warp at stage zero
waits until all 384 threads have arrived. Its GPU
release comes after that join. Each input producer
must acquire all 16 releases before overwriting its
part of a region. The two counters for adjacent
regions remain distinct and are cleared only between
grids joined by stream events. The original memory
allocation and clearing extent are retained to avoid
changing the other counter addresses for this test.

## Forward progress and recovery

Posting the output of visit i inside visit i+1
requires permission to read input i+1. The input pair
makes i+1 after the releases for i-1. These releases
occur during visit i. The opening windows have no
such predecessor. I checked the dependencies of all
three live grids including both computing groups in
the two input clusters. The older layout variants and
the last two layers keep their separate releases.
The output wait for L2 credit remains at step 13.
The next input check is still at step 14 of the
current visit and still uses the asynchronous proxy
fence before its first transfer.

A timeout during input reuse suppresses further
publications by that input block and redirects its
writes. Failure of an L1 output permission check can
also suppress the signal its input writer now awaits.
Both waits are bounded. The input read and write drains
are separate from each other and from the live rows.
The per-slot abort flag remains sticky through the
second pair. The host can replay the entire slot without
using any of the paired kernels before emitting it.

## Verification

I changed only layer_flow.cuh. On CUDA 13.4.92 the
live main kernel uses 157 registers and has 3272
instructions in the disassembly including padding,
down from 3288. The live side kernel still uses 166
registers. Both local toolkits produced 42 unchanged
kernels out of 44 against edb2db62. In the live main
kernel I counted three static global release additions
instead of four. The three live kernels retained all
640 quantizing multiplies with the original opposite
source register parity. I checked the five bounded
wait paths in the main kernel and the other five in
the middle and side kernels.

The revised graph had 104011776 vertices and 179035900
edges with no cycles or count errors. I checked the
order from the final incoming wait to the new shared
release for each group on each transition, 405312
paths. A second test tracked each part of the input
through 342 schedules including 334 with retries.
This included both missing input releases and failed
L1 writers. All six negative controls failed as
intended. The test covered 82342656 actor steps.

The extracted input address test was identical to
the parent test covering 415236096 vector writes per
bundle and both drain and normal layouts. The extracted
arithmetic test was also identical to the earlier test
of 17472 tiles with 54962159616 signed products and
25536 final output sums. The host launch tests on both
toolkits used simulated CUDA operations, 23 scenarios
and eight negative controls each. CPU tests and static
instruction counts cannot establish the speed of a
GPU launch. The in-graph digest and clearing from
5e013733 and the alternating weight reuse schedule
from f135229d remain in this version.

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
Staging reproduced all 44 kernel bodies with 12.8.93.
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
