# Alternating which operand a block publishes

## Timing question

Can a single request per active publisher keep the
equal volumes of the 1261.065 TOPS alternating pairs
while saving address and synchronization work?
The prior static checkerboard at 1252.872 reduced the
request count yet left some ranks with 448 KiB and
others with 384 KiB per subsequent visit. A separate
barrier pair in ce76fd98 reduced the notifications of
the control and measured 1255.690 TOPS. Here the aim
is to reduce both issue and release work while
keeping each publisher at the same volume over the
visit. I estimated 0.3 to 0.9 percent overall before
evaluation. An uneven critical path on any one step
could eliminate the benefit.

## Layout and lifetime

A column of four ranks and a row of four cross at
each block. Assign each rank a weight slot by the
low bit of row XOR column. In its weight slot a
rank supplies either the low or high 32 KiB plane
of W for that column, selected by bit one of its
row. In its other slot it supplies either the low
or high 24 KiB plane of X to its row, selected by
bit one of its column. There is one contiguous TMA
multicast per active rank and one 1 KiB bias
request per rank at grid entry. All four recipients see
the original layout. Each row has both X planes
on every step. Each column has both W planes on
every fresh step. A fixed slot always carries
the same operand on a particular rank.

The first visit needs eight transfers of each
operand per rank. Each of the next 127 visits
needs eight X and seven W transfers. That makes
416 KiB on all ranks after the first visit.
The weight panels at steps 14 and 15 survive
the visit boundary. Return them after steps zero and one
of the next visit, when they were last read.
X releases immediately after local retirement.
A sender only waits when it will overwrite the
slot. The parity of the preceding transfer is
the low bit of 1 XOR (g shifted right one), with
an additional XOR of the low bit of the visit
number for W. This counts the skipped requests.

For each peer a four-bit mask covers the normal
even and odd returns, followed by the last two
steps where only X can be returned. Each sender
needs three remote signals per transfer. The
local gate, final wait and deferred projection
readers are the same as in the direct control.
The last odd return is not needed. The total
per main grid is 215152 multicasts and 644952
remote signals. The payloads, bias, addresses of
outputs and ordered digests do not change.

Relative to the control, that removes 34.77 percent
of the X and W multicast instructions and 43.74
percent of the remote returns. Sums count executed
transfers at the source. Total X and W traffic at
the source remains 2818572288 and 3292004352 bytes
per main grid. Two operands share an affine address
calculation so the producer can select a single
transfer size, multicast mask, base and stride.
In this grid only, even steps have X publishers
on one checkerboard and odd steps have them on
the other. The full projection and ordinary
grids change together.

## Selection and validation

I screened 120 pairs on CUDA 13 and rebuilt a
short list with CUDA 12. The common repeated
region on 13 has 449 ordinary and 513 projection
instructions including the producer paths, with
32 tensor instructions in each. The corresponding
control counts are 465 and 528. The new kernels
use 160 and 156 registers. The other 32 kernel
bodies agree with the parent on both toolchains.
The side, middle and partial blocks are unchanged.

Two dependency graphs model all seven clusters
and all 2048 stages. The ordinary graph has
5046272 vertices and 8070720 edges. Including
43008 projection readers gives 5246976 vertices
and 8413776 edges. Traversing in topological order
checked 873936 reuse dependencies per graph. For
each sender it also checked the ordering of the
previous barrier phase and the next arrival. Each
graph had 644784 remote arrivals with a following
wait. The remaining 168 signals for the last even
step have no subsequent overwrite. Two induced
cycles and four missing or early dependencies
were caught. An independent replay of the actual
mask and parity calculations in two rank orders
checked 1289904 deliveries, 429856 waits and six
negative controls. This models intended ordering
and cannot establish device progress.

The address tests covered 8960 layouts, 76231680
positions and 64438272 requests with 26 negative
controls. The main-grid byte counts were 2818572288
for X, 3292004352 for W and 114688 for bias. The
descriptor tests checked 368640 pairs and 98304
masks. The separate projection test covered 2621440
bytes with four negative controls. Layout selection
covered 35 placements, 210 timing cases and 2566
failing calls, plus a replay of 1703116800 vector
accesses. The host mock checked 811008 schedules,
2433024 bundles and 55148544 grid launches. Full observations, diagnostics, negative
controls and earlier runs are in alternatingroles.md
and the linked notes.

## Credits and unchanged work

This is a derivative of f135229d on this account.
It keeps the two weight senders per column, warm
activation placement test and dense arithmetic.
The earlier static checkerboard ca4edc28 is the
starting point for the two activation planes and
the separation of the last reads. The split in
0be6f714 and the extra barriers in ce76fd98
motivated returning to a single whole operand.
The reduced
returns in b3b59f7d by 0xChqrles motivated the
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

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 34 kernel bodies with 12.8.93.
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
