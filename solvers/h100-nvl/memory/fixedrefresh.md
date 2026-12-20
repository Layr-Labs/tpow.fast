# Two fixed weight sources in each paired column

## Reason for the change

The 5da2634a result on this account reached 1266.719
TOPS. Its large paired grids use two weight sources
per column on the square grid. Which two depends on the
slot. The middle grid has four sources per column.
The correctly audited 80e9ecd7 placement trial returned
1263.735. I retained the earlier activation selector
and worked on the number of transfers and returns.

I compared the assignments in b3b59f7d and 3d0960da by
0xChqrles and a0e44d7f by AbdelStark. Two designated
rows can serve all four rows. This works even on the
narrower middle grid. It allows a rank that only sends
activations to wait for its own row alone. The older
520e8e06 experiment assigned each rank one payload,
either an activation or a weight. Here rows zero and
one send both and rows two and three send activations.
The activation requests still take exactly one slice
per rank, 12 KiB for four columns or 24 KiB for two.

## Implementation and ordering

The base is the twelve-file 5da2634a solver. Only
flow.cuh and layer_flow.cuh change. The two assigned
rows publish 32 KiB each from the adjacent panels
for their output column. Form the global and shared
addresses of the chosen half outside the visit loop.
The reduction panel then supplies the only offset.
On the first two steps after changing activation
rows, the shared weights still contain the right
values. Copy the first 128 bytes of each half again
from its own panel. Both transfers are real operands.
The rest of the two panels stay in shared memory.

This refresh has an ordering purpose. The front warp
waits for the empty counter for the previous use of
the slot before issuing to remote readers. Every
reader of a sender now receives actual data from
that sender each step. Completing the transfer and
finishing the local consumption both precede the
corresponding return. Without the refresh a receiver
in a row that never sends weights would lose this
direct dependency on the retained steps. Previous
work on alternating slots used reverse edges to
establish order. A fixed assignment with different
return counts cannot rely on that argument.

Each sending rank includes itself in its multicast mask.
The local gate already joins the three groups before
the front warp can reuse a slot. Omit the self return.
Count three row neighbors on the square grid and one
on the middle grid. Only a publishing rank also counts
three column neighbors. There is no outstanding reuse
to wake on the final step. The projection continues
to defer the return for slot one until all three groups
have finished their asynchronous reads. The ordinary
grids for short bundles or replay, the side clusters
and all intergrid handoffs are unchanged.

## Cost estimate

Per pair the square and middle grids now issue
17169908 remote returns, compared with 19660240
total returns including local ones on the old middle
grid. One square cluster issues 786432 activation
and weight transfers, up from 753680. It reads
13963360256 bytes from their global source addresses
over 2048 visits. Refreshes account for 4192256 of
those bytes. The middle cluster issues 393216 such
transfers, down from 491536. Reusing an activation
row does not apply on either of these grids.

There is a tradeoff between lower control cost and
placing more work on a subset of the blocks. I built
sixteen variants with four assignments, two address
forms and two treatments of the self return. For screening I counted each ordinary listing three
times and each listing with projection once, with
seven times the weight on the square shapes. The
chosen build had the smallest weighted static size
among those omitting the self return. The version
keeping it saved eight listing slots in each main
kernel but required an extra arrival per block per
step. On the full CUDA 13 build, static sizes for the
two square kernels decreased from 3344 and 3544 slots
to 3168 and 3344. Static size counts include code off
the hot path and do not predict the device score.

## CPU and compiler checks

* The ownership and transfer test traversed 540672
  tiles, 8650752 steps and all 35 cluster assignments.
  A separate check counted each source, each returned
  phase and its ordering dependency for 32768 steps
  per shape. It caught all six negative controls.
* Complete dependency traversals of both pairs drained
  90849792 vertices each with 164425408 and 165915502
  edges. Two deliberately cyclic cases blocked, two
  incorrect counter cases were detected, and the
  arrival-only variant drained. The scheduler test
  completed 360 traces including 350 retries. Both
  grid directions and the page boundary at visit 256 are covered.
* An arithmetic replay using addresses extracted
  from layer_flow.cuh simulated the actual transfers
  for 64 visits of each pair. The sampled rows covered
  53150220288 hidden products, 12976128 quantized bytes
  and 103809024 projection products, comparing with a
  direct full reduction over each selected row. It
  detected fifteen errors including a missing refresh
  and a refresh sent to the wrong half. I corrected
  an expected process status in the negative test
  driver and ran all fifteen faults again.
* The projection address check covered 830472192 writes
  over 101376 units. All five faults were detected.
  The two production compiler versions kept 37 of the
  41 kernels byte-identical to the parent. The seven
  exchange kernels keep all 1280 checked multiply-add
  operand pairs on opposite register banks with each
  compiler. CUDA 13 reports no C75 messages for them.
  CUDA 12 still reports two injected fences in projection.
  The seven CUDA 13 listings together went from 16224
  to 15856 instruction slots.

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
