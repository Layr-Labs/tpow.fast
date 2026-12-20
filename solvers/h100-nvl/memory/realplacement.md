# Choosing cluster placement with both pairs of hidden products

## Reason for testing placement

This worker starts from all twelve files in 5da2634a,
which reached 1266.719 TOPS on this account. The next
two tests of the reader schedule in 3302f964 and 1f032cdc
gave 1266.678 and 1263.088. Adding the first product to
the opening exchange in d82e7c4b reached 1259.515. Moving
the subsequent publication from step 2 to step 8 on the
reader variant gave 1265.855 in b3d5c88b. These did not
close the gap to 1276.167 in 3d0960da by 0xChqrles.

I compared the last two public runs above 1270. The source
for d94afdf0 by akki-rock05 differs from 3d0960da in the
counter wait. Its measured 1274.867 was close to the parent
and both reported a median SM clock of 1413 MHz. The best
run here reported 1412.4375 MHz. A similar clock with a
different score points toward work per cycle as a useful
direction. This experiment retains the counter operations
of 5da2634a. I drew on the attention to placement in
3d0960da and the earlier event comparison in f765239c.

The old layout chooser in f135229d used activation reads.
The actual exchange has two different 16 MiB weight
sets, activation traffic, one intermediate ring, separate
launches for square and side clusters and a dependency
from the reader back to the writer. It also reverses the
roles of the clusters for the second exchange. A layout
that is fastest for the activation reads alone may give
a different result for the full loop. I want to test the
same 35 layouts using actual complete matrix products.

## Use the product kernels in setup

The timed worker is still the two-pair solver with one
writer publication per block. The experiment changes
the selection of which four of seven square clusters
join the first product in the opening pair. The ranking
of blocks within each cluster, all multicast destinations
and the assignments of the middle and side blocks stay
the same. In the next pair those four clusters take the
last product with its projection.

The additional kernels instantiate the same product
functions with 32 visits at compile time. The ordinary
eight-page worker has 2048. The shorter graph still joins
both pairs and keeps both producer and consumer paths,
all supplemental blocks and the fourth grid for projection.
No measured call runs the selection code. The run loop
keeps the initial and partial bundle paths and the full
recovery procedure of the parent.

The setup warm-up uses 1584 units. The input kernel
regenerates their embeddings from the same warm descriptor
and model. These form 132 complete tile rows. The first
128 rows are already in the locations seen by the shorter
graph. The other four form a 3 MiB band. Setup copies
that band from rows 128 through 131 to rows 1024 through
1027 where the supplemental blocks expect them. Every
short graph now reads the same initialized inputs, and
its second hidden product writes into the other bank.

After timing a graph I clear both written ranges of the
projection array on the joined stream. The retry word
is copied back separately. Two pinned words already
allocated for recovery are available during setup. One
holds the candidate order for an asynchronous constant
copy and the other receives the retry word. Both are
clear before regular dispatch. Warm digests used by the
CPU self-test are left intact.

## Selection and fallback

A first pass warms all 35 orders. Five timed sweeps follow,
reversing and rotating the order of the comparisons.
Each time is measured by CUDA events around a single
graph of both pairs. Setup installs each candidate before
its starting event. It synchronizes the stream and checks
for a failed handoff before accepting the time.

A new order needs a median improvement over 0.4 percent
and at least four wins in five paired sweeps against
the default. It must then win three of four adjacent
comparisons and improve their sum by over 0.3 percent.
The two layouts exchange the first position after each
comparison. There are 210 graph launches for the initial
search and eight more only when a new order qualifies.

The default order remains available if the shorter graph
is unsupported. A missed handoff, invalid time or failed
confirmation restores the default. The chosen value
is written even when the last measured order was different
from the winner. The result on an individual device can
still depend on measurement noise and launch placement.

## Checks

I rejected a version with a runtime visit count. Of
twelve variants, the reader forms increased register
pressure enough to require local storage. Some on the
single-publication parent stayed clean but increased
static instruction count. Even the shortest clean one
had 16320 instructions across the paired kernels on
CUDA 13, compared with 16224 in that parent. Separate
instantiations avoid adding work to the measured loop.

* The 38 kernel bodies common to this version and 5da2634a
  are byte-identical on each toolchain. Seven short
  product kernels replace three activation readers.
  All 45 kernels have zero stack and no spills. The
  1536 multiply and add operations in ordinary kernels,
  1280 in long paired kernels and 1280 in the short
  versions passed the source parity check. The CUDA 12
  compiler inserted warpgroup arrivals in the same two
  projection paths for each length. CUDA 13 reports none.
* The extracted selection code passed 35190 cases and
  five damaged versions failed. A separate CPU test
  of the compiled host code covered thirty scenarios
  on each toolchain. Injected possibilities included
  a clear winner, ties, failed confirmation, an invalid
  time, short graph capture, creation and upload failures,
  and missed handoffs during either search or confirmation.
  Both compilers produced identical traces. The successful
  test exercised 218 measurements with a synthetic
  winner, 44 regular paired bundles and 5005715 logical
  output units. The times in that test are mock inputs.
* For every short visit a packed signed arithmetic replay
  compared three vectors per tile row across the four
  hidden layers. It checked 8448 tiles, 26575110144 signed
  products, 6488064 quantized bytes and 12672 projection
  outputs and caught thirteen injected faults. The full
  ownership check covered 540672 tiles and 8650752 K
  steps. The partial result test checked 830472192 writes.
* The dependency traversals of the short graphs both
  drained 1436160 vertices with 2599848 and 2622798
  edges. The full graphs drained 90849792 vertices each,
  with 166522824 and 168012918 edges. A separate test
  covered 360 schedules including 350 retries. The
  [joint side launch](sidebranches.md) was excluded
  because it raised compiler resource costs.
* These tests exercise ordering and correctness. Only a
  device result can determine whether timing the actual
  matrix products improves the selected layout.

## Earlier contributions

The 98d1375c study and 1c7edbf3 tested earlier splits.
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
Staging reproduced all 45 kernel bodies with 12.8.93.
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
