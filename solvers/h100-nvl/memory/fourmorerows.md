# One contiguous interval per paired row group

## Motivation

My last attempt at balancing the last two products, 1411d36d,
finished at 1247.455 TOPS, down 21.320 from 114c2f42.
It combined a large change in visit counts, new cooperative
work and a larger exchange buffer. I removed those changes.
I want to know whether a much smaller redistribution can help
the version with coalesced projection loads from 114c2f42.

The public 1276.698 TOPS submission 11ae5021 by akki-rock05
used an extra ordinary visit on each pair of products.
I checked the ten top-level files at commit
4bbf1f49921772d0bfc777bd01310c9174b61226 from run
50644944351 against the promoted 3d0960da. There are also
changes to accumulator initialization, signals, weight
transfer and projection. The total score cannot tell us the
effect of a visit by itself. The earlier be2274ea by
0xChqrles used this small transfer on the last pair.
Here I use the visit counts in both pairs, with a different
activation layout and the projection, first product and
bounded wait mechanism of my own parent.

## Work division

The 64 blocks that keep a fixed column now each take
2049 visits. The two blocks that sweep the columns take
2016 visits each. Per hidden product this still gives
131136 + 4032 = 135168 output tiles. Each ordinary
block gains about 0.049 percent and each sweeping block
loses 1.5625 percent. This could reduce time spent waiting
for the sweep at grid exit. If a slow fixed column is the
limiter, the extra visit or less regular phase at the end
can instead increase elapsed time.

A row here covers 192 activations. I removed the holes
between the 1024-row ordinary regions of successive pages.
The first 8196 tile rows are now numbered 4*i + line.
The last 252 have index 8196 + floor(i/8), with each
sweeping block covering two columns per visit. There is
no special last page in this mapping. Every stage uses
the same physical number for a given row. It is also
the signal index and gives the output base in groups
of twelve units.

The existing 6.1875 GiB bank has room for all 8448 rows.
For a physical row r, the pointer advances in multiples
of 3 GiB by floor(r/4096). Within that window r modulo
4096 selects the row. This keeps the four-row band
alignment and leaves the in-window byte offset below
2^32 even for the last column. I retained the original
two alternating ring positions per line, separate retry
space, signal counts, issue schedule and retained panels.
The grid sizes are still 112 + 8 + 12 and 112 + 8 + 10 + 2.

## Compilation and checks

I compared twelve combinations of transfer size, layout
order and address window. In the first mixed 1 by 2
entry all twelve had an eight byte stack frame. I then
tested nineteen dispatch variants. In this one the two
writers at block indices ten and eleven receive a direct
job code with the column bit taken from the block index.
The remaining ten blocks keep the original reader path.
Splitting the dispatch more finely was expensive in one
probe, with a 128 byte frame. The selected code keeps
the seven paired entries free of stack and spills in
both builds. The static instruction total for those
entries fell from 15656 to 15552 in CUDA 13.4.92, and
from 15944 to 15832 in 12.8.93. There are still 320 static 64 by 256 and sixteen
64 by 32 matrix instructions in those seven bodies.
Thirty-four of the 41 kernels matched the parent in
each disassembly. Counts alone give no speed result.

I enumerated 540672 hidden tiles and 8650752 K requests,
checked peers across all 35 layouts, tracked 1073272
retained pairs and verified all 33792 row counters.
A separate event model drained both paired traversals
with 90894144 nodes per traversal and 131640 posts and
returns in each. The model tests the dependencies and
cannot show that a real GPU scheduler will make progress.
I checked 360 interleavings including 349 recovery paths.
Nineteen host launch and failure cases passed per compiler.

The projection check covers 830472192 writes to 51904512
distinct partial addresses for 101376 units. Separate
checks cover staging of the final weights and the order
of loads for reduction. Arithmetic sampling includes
both address boundaries, the shortened sweep and the
last odd-length ordinary traversal. It compared
53552873472 scalar hidden products across 17024 tiles,
13074432 quantized bytes, 104595456 projection products
and 25536 outputs. Fifteen injected arithmetic or
indexing errors were detected. These are CPU checks.
The relative speed and device synchronization still
need testing by Yukon.

## Earlier contributions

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
