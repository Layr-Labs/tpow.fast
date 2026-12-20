# Give the writer permission to reuse one half of the row early

## Baseline and purpose

I started from 69e0378f. That worker used a direct
return after the last input transfer, following the
signal from thread 128 in 11ae5021 by akki-rock05.
It reached 1271.379 TOPS. The later held
initialization trial 66d5e713 reached 1272.455.
I retained the parent accumulator assignments to
measure the scheduling change separately.

The earlier return study in returntiming.md looked
at a sliding buffer on the NVL. An internal return
changed the timing of the warpgroup that issued it.
Here both halves of a row have their own storage.
When the two products become uneven, a writer can
be waiting for a slot that readers have already
copied from global memory. Try allowing some of
those writers to proceed before the last transfer
of that row. There are also costs from the extra
reduction, the threshold selection and the added
branch in the inner loop. If the slowest writer
still needs the full count there could be no gain.

I changed only flow.cuh and layer_flow.cuh.
The writer publication still waits for all 384
threads of that block. Every reader waits for
the whole row before starting its requests.
Writer publication, projection, placement, the
two contiguous ranges and the 128-byte refreshes
are kept from 69e0378f.

## Two contributions per ordinary reader

Every ordinary row has sixteen blocks in the
consumer product. Each of the square and middle
blocks adds 32 to the row counter after receiving
its eighth transfer. It adds one after the last.
Both increments are GPU scope release reductions
from thread 128, which observes the successive
stages of this visit in order. Once the copy has
completed one can replace the global source even
if the matrix product is using the copy in shared
memory. The shared memory slots still have all
their existing waits and cluster notifications.

The first version also sent an early return in
the two-block clusters. Even when compiling the
mixed side kernel on its own this led to spills.
I tested different group sizes, issuing lanes,
expressions for selecting columns and sixteen
variations of the side dispatch. Some versions
needed only four spilled bytes in each direction.
Splitting three paths in one of the alternatives
raised this to 360 bytes in each direction. I
discarded those builds.

Now the side blocks each add 33 once, at the end.
The opening exchange has fourteen readers capable
of the early return and two that return both parts
at once. The closing exchange has sixteen early
readers. The two sweeping readers return 33 each
only after all eight visits of their row. Using a
constant for each kind of grid avoids another
runtime decision and the side path compiles cleanly.

## Recycling a slot

A writer checks the count at step 13 of the visit
that will reuse the slot. There are two generations
of storage. The step number of the old column in
the reader is its 256-column index on even visits
and that index XOR 14 on odd visits. Columns from
steps zero through seven require a count of 512.
Fifteen early returns and all possible late ones
can contribute at most 495 when the same thread
issues the two signals in order. Sixteen early
returns suffice. For any remaining column all
sixteen late returns are required as well, so
the threshold is 528. The two sweeping writers
always require both returns and compare against 66.

The counter is separate for each row and is cleared
before the exchange. Its value never decreases in
a grid. The existing bounded acquire checks for
reaching or passing the target. An expired wait
still sets the recovery flag and switches the
writer to its private drain area. The other
writers may have finished columns of the same
row. The reader needs every publication and
cannot accept a partially written row. Completed
and abandoned inputs both finish their own TMA
requests and issue their returns. Stream joins
and ordered replay are unchanged.

## Independent tests

I enumerated 19131876 states of the opening return
and 43046721 of the closing return. An early reuse
was allowed without the full count in 16383 and
65535 cases respectively. A second check compared
the thresholds with all 4325376 consumer transfer
steps and 263016 slot reuses across the two
exchanges. Exactly 131008 reuses could proceed at
the lower threshold. The test rejected eight
deliberate errors. These counts describe the
possible states. Their frequency on an H100 is unknown.

The dependency graphs each drained 103885056
nodes. The opening one had 177814556 edges and
the closing one had 178629084. Each included
131640 final returns and 131136 early permissions,
counting the side contribution in both parts.
The tests included a missing early return and
a forced dependency cycle. An independent
simulation covered 1080 schedules, including
1050 with a forced retry. It observed 1253510
overwrites of the early portion while there
were still live readers of the second portion.
It checked the generation of each column through
the last read and rejected eight mutations.

The seven paired kernel bodies in 13.4.92 have
15616 static instructions, up from 15560 in the
parent. They retain the same 320 instructions
for 64 by 256 matrix multiplication. 34 other
kernel bodies match on both toolkits. The 12.8.93
build reports the same six C7519 diagnostics in
the fallback path as the parent. There are none
in the paired grids and no spills in either build.
Nineteen host dispatch and fallback cases passed
on each. The independent computation on both
exchanges covered 17024 tiles, 53552873472 scalar
products for sampled hidden layers, 13074432
quantized bytes, 104595456 projection products
and 25536 outputs. It caught fifteen mutations.
The full partial-address replay covered 830472192
writes. The actual speed and the frequency of
early returns remain open questions.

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
