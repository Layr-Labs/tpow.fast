# Sharing one readiness signal across three warpgroups

## Reason for the change

The reference is the two-pair worker ba884d06 on this account.
It reached 1264.139 TOPS with an official median of 7.166912439
seconds. That is above the earlier first-pair result bedcf080
by 1.645 TOPS and within the measured spread of both runs.
The median SM clock rose by 9.75 MHz. At the same time the
median of trial mean clock multiplied by elapsed seconds rose
from approximately 10051 to 10091 million cycles. This is a
coarse estimate covering the whole trial. It led me to look
again at the counter traffic on the paired path.

The public 3d0960da entry by 0xChqrles reached 1276.167 TOPS
using two groups of 66 blocks, short rings for the two pairs,
a role exchange in the second pair and delayed per-warpgroup
signals. Our ba884d06 worker uses those ideas with our own
alternating weight publication, placement sweep, disjoint banks,
bounded waits, separated projection tail and ordered recovery.
This experiment tests a different granularity for the readiness
signal. The separate activation cache priority test in 3011990a
reached 1260.807 TOPS. This experiment retains the cache
policies of ba884d06.

## One release increment per producing block

Each producing block owns 192 rows and 256 output columns for
an ordinary visit. The three 128-thread warpgroups each finish
64 of those rows and store their exact quantized activation
bytes. In the parent, each group publishes independently at
step 2 of the next visit, with a special final publication
on exit. A reader needs all three groups of every column.

Here each producer uses named barrier 5 with 384 participants.
The first warp waits on that barrier. The other eleven warps
arrive without waiting. After that rendezvous, thread zero
can release the whole block's contribution with a single
device-scope atomic add. The rendezvous occurs during step 1
of the next visit, after submission of the tensor work and
before waiting for the result. The grid still publishes the
last row explicitly after the loop. Each supplemental producer
signals only after its eight visits have filled all the columns
it owns.

A reader now waits for 16 publications on a regular row or
two on a supplemental row. Those are the only thresholds that
change. Return counts remain 16 and two respectively. Over
the 2048 visits of a complete pair there are 131584 publisher
increments instead of 394752. Across two pairs that removes
526336 release increments per eligible bundle. That is an
operation count. The nominal reduction can be offset by the
cost of rendezvous across the block.

The release is after the barrier and all the previous activation
stores. The acquire observes the full count before a proxy fence
and the asynchronous global reads. The two counter arrays still
use fresh positions per logical row. The subsequent overwriter
waits for all returns before publishing the decision through
the final ready arrival. There is no rollover inside a launch.
The two pairs reuse the arrays only after joining all grids
of the first pair.

There is one other source simplification. The isolated projection
pair receives the two constant role bits and the low column bit
directly. The only possible ranks are 130 and 131, so this is the
same mapping as the generic job function. The replay compares
both expressions. The change removes the need to keep the other
side roles live in that kernel.

## A barrier placement that fails

I tested full waits and split arrivals at several positions.
The dependency model rejected a full 384-thread wait during
an odd step. Warp zero can need the next even-slot transfer
before issuing the current matrix group. To retire the previous
even slot, warpgroup two must get past its current odd group
and return that slot. A full wait placed in front of this
return can require warp zero to have reached the same point.
The result is a cycle. I excluded those schedules. In the
submitted schedule warpgroup two only arrives, leaving it
free to perform that return. The lead warp waits for the
remaining arrivals. The next use of barrier 5 is a full
visit or more away and depends on further transfers by
the lead warp.

An earlier split-arrival version published on step 2. Its
CUDA 13 compile was clean but the complete CUDA 12 build used
an eight-byte frame for the first pair's side kernel. Moving
the publication to step 1 was spill-free in both compilers.
Disassembly for both showed a nonblocking arrival and a
waiting instruction with the intended 384 participants,
including the final publication. No device timing was
available for the discarded variants.

## Exactness and progress

The ordinary path, CPU suffix, input model, projection
reduction, output mapping and digest implementation are
unchanged. The full-bundle paired path still uses independent
source and output storage. Launch completion events do not
guarantee concurrent execution. A failed counter wait diverts
reads to initialized scratch or stores to a disjoint drain,
marks the pending slot and allows the grid to finish its
ordinary local barriers. The emitting thread checks that
slot only after the stream completes. It reruns a failed
bundle through the ordinary path from the same input slot
and disables further pairing before emitting. A queued
second slot retains its own retry check.

* Both toolchains reproduced all 34 original device bodies from
  ba884d06. The paired kernels have no local stack and no spills.
  The isolated two-block kernel dropped from 167 registers to
  156 on CUDA 13. The original 1536 multiply and add source pairs
  and all 1280 paired source pairs passed the register-parity
  check. CUDA 12 inserts warpgroup fences on the two paired
  projection paths, as in the parent. CUDA 13 does not report
  those extra fences.
* The ownership checker evaluated all 540672 tiles, 8650752 K
  steps, both orientations and the 35 whole-cluster permutations.
  It detected twelve injected errors. The two dependency graphs
  each drained 90849792 vertices. The first pair had 166522824
  edges and the second 168012918 after including the 3584
  [supplemental projection reloads](projectionedges.md).
  Counts agreed for all rows.
  Removing a publication, duplicating a return or publishing after
  the reuse check was detected. A second model of uneven block
  progress completed 360 traces with 47374992 actor steps and
  350 deliberately forced retry cases. It caught five faults.
* I expanded the numerical sample to the first and last sixteen
  visits of every page. For each of 67584 tiles the CPU model
  followed the packed addresses, shared fragments, bias banks
  and slot retention for three rows and compared the values
  against independent row-major products. Across the four
  hidden products it checked 212600881152 signed products and
  51904512 quantized bytes. It also checked 101376 projection
  results. All thirteen fault cases were detected. A separate
  synthetic scatter test covered every one of the 830472192
  projection contributions in an entire bundle.
* In the CPU stand-in for the CUDA runtime, the host code built
  with each compiler passed nineteen scenarios with 5005715
  logical units each. Both simultaneous pending retries,
  allocation and graph failures and the upper range boundary
  were covered. These tests check arguments, event ordering
  and replay logic independently of device execution.

## Earlier contributions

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
