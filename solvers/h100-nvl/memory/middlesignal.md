# Publishing a completed row at step 8 of the next visit

## Which comparison changed the design

I compared the 1276.167 TOPS submission 3d0960da by
0xChqrles with our 1266.678 result 3302f964. Both keep
two groups of 66 blocks working on successive hidden
layers. Both can run the issue warp ahead during the last
steps of a visit, and both publish the previous row when
the next visit is underway. The leader also gives one
group a head start at startup. The question here is how
much separation can come from the order of the useful
tensor work and the handoffs throughout both products.

The baseline is all twelve files in 3302f964. In the
intervening tests a single writer publication per block
in 5da2634a gave 1266.719, combining the two changes in
1f032cdc gave 1263.088, and concurrently feeding the first
two products from four input blocks in d82e7c4b gave
1259.515. I returned to the original 66 and 66 schedule
for this comparison. The earlier attempts with reduced
active block counts included 98d1375c and 1c7edbf3.

## One change to the steady state

The producer now issues matrix work through step 8 of a
visit before it posts the previous row. The parent posted
at step 2. There is no added delay loop. In either case
the last visit's output is published at the end of the
grid. This moves the store notification away from the first
requests in the new visit. The main hypothesis is that
the two products might compete less often for activation
and weight transfers when they are separated for longer.
A risk is having less room for latency at the other end.

The sixteen column blocks still each send three increments
after their stores and group barrier. The last two blocks
on a side still take eight visits to cover sixteen columns.
They send a total of six increments for their shared row.
The readers acquire the corresponding count at step 13,
fence for the asynchronous proxy and release their previous
global row after the last transfer completes. The producers
check for sixteen or two returns before overwriting a row.
Both sides still use two physical slots per logical row.
The bounds on the waits, isolated recovery storage and
replay of the entire affected bundle are unchanged. The
first and partial bundles use the ordinary schedule.

## Estimate the timing margin

I used a scalar model before relying on device timing.
One time unit represents one of the sixteen K256 steps.
Let the start of producer visit i plus two be time zero.
The writer reuses the storage of row i and makes its
previous row i plus one visible after P + 0.5 + L.
P is the zero-based publication step, and L represents
the visibility delay. A reader stalled at its step 13.5
check still needs 1.5 steps and an additional return time
H to release row i. The writer tests for that return at
13.5. The remaining time in this particular chain is

    11.5 - P - L - H

The model swept producer lengths from 17 through 20 steps,
six reader length differences from -0.5 through +1,
five visibility and five return times between 0.125 and
1.5 steps, and two initial offsets. Over 512 visits per
case I propagated the release of each reused slot and
the readiness of each next row, with the first 16 handoffs
excluded from the summary. The local margin formula does
not depend on the full visit lengths or initial offset.
Those factors affect the relative phase.

Across the 1200 cases for step 8 the local margin ranged
from 0.5 through 3.25 steps. At step 9 it was negative in
48 cases and at step 10 in 480. For equal product lengths
the median offset between read visit i and write visit
i plus one moved from 0.443 to 0.763 of a producer visit
when changing from step 2 to step 8. This describes the
model. It does not bound actual latencies, quantify cache
contention or predict a score. If the projection dominates
a pair already, the phase change may have little effect.

## Implementation checks

I compiled sixteen small variations of the producer paths
on CUDA 13, including both publication counts and separate
choices for the extra row. Step 8 with one release per
warpgroup kept the shortest static length among the tested
step 8 versions. It ties several earlier and later versions.
Moving the extra row to a separate schedule raised the
static instruction count. One such option at step 7 also
required local stack and spill traffic.

* Both full builds preserved 36 of the parent's 41 kernel
  bodies byte for byte. All five containing a producer
  changed. The total static length of the seven paired
  kernels went from 16032 to 15968 instructions on CUDA 13
  and from 16336 to 16272 on CUDA 12. Both retain 336
  integer matrix instructions, 267 shared loads and 64
  warpgroup dependency barriers. Both passed register bank
  checks on 1280 multiply and add operations in paired
  kernels and 1536 in ordinary kernels. CUDA 12 has its
  previous two compiler-inserted warpgroup arrivals in
  projection paths. CUDA 13 has none.
* Two independent graph traversals with the new handoff
  position drained 90849792 vertices each, with 166526474
  and 168016568 edges. The second includes the additional
  [projection loads](projectionedges.md). A late publication
  at step 14 introduced a cycle in the control. Missing
  or extra increments failed the count checks. There were
  394752 producer releases and 131584 returns per pair.
* The complete ownership test covered 540672 tiles,
  8650752 steps and all 35 square cluster assignments.
  A simulation of uneven progress passed 360 schedules
  with 350 retries. The extracted reader switch passed
  526336 cases with 263168 forced misses. The address
  checks included 8889766 fallback transfers.
* A packed signed replay matched 53150220288 products,
  12976128 quantized bytes and 25344 projection outputs
  against direct arithmetic. Thirteen injected faults
  failed. A second check followed 830472192 writes into
  the partial results. The compiled host code passed
  nineteen scenarios per compiler, including two pending
  retries, capture failures and ordered output of 5005715
  logical units per scenario. The models verify properties
  of the schedules. Only the official run measures the
  full implementation on an H100 NVL.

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
