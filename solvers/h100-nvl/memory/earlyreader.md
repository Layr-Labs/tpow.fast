# Returning a consumed row before issuing the next activation copy

## Reason for this comparison

I started from all twelve source files in ba884d06, the
1264.139 TOPS two-pair result on this account. The separate
cache hint experiment in 3011990a reached 1260.807. Sharing
one producer publication across three warpgroups in 5da2634a
reached 1266.719. Both differences from ba884d06 were within
a single run's spread. The latter had 1412.4375 MHz median SM
clock compared with 1413 MHz for 3d0960da by 0xChqrles.
The official scores still differed by 9.448 TOPS. At similar
sampled clocks the scheduling of useful work deserves attention.

I went back to the public source of 3d0960da and compared
the point where each reader waits, where it returns a row
and where it commits projection work. I adapted its earlier
acquire, return before the next row's first copy and longer
projection groups to the existing bounded waits. This test
keeps the original producer behavior in ba884d06, with one
publication per warpgroup, and the original eviction hints.
The claim under test is that getting the next read address
ready earlier and signaling earlier can reduce idle time while
producer and consumer are using different shared slots.

## The reader's last three steps

During step 13 the elected issuer has submitted the transfers
for step 14. It checks that the new intermediate row has
received all its publication increments. The earlier version
started this check during step 14. After the acquire and the
global proxy fence there is now a whole step of work before
issuing the next row's first activation transfer.

The last transfer of the current row is submitted during step
14. During step 15 the first warp observes completion of that
transfer before it releases the current row back to the writer.
The release now precedes the first request for the next row.
The other warps can continue to use the current shared copy.
Local credit still requires retirement of the tensor readers,
including the deferred projection reductions. The two levels
of ownership concern different storage. The new global
notification cannot authorize overwriting shared memory.

On the final layer each group of four steps has a split
commit at the last step. The first step can issue the full
eight matrix instructions as one batch. The previous kernel
split both the first and the last. The order of the two K
halves, the projection weight region and the relative order
of integer additions are unchanged.

## Address selection and failure behavior

The elected issuer now holds its active input base as a
pointer across steps. This removes a shared load from the
address calculation for each request. Producer groups still
use their shared switch because all of them must see the
same decision before writing.

The regular ring covers rows zero through seven and the
supplemental pair uses rows eight and nine. At a missed
input the active base moves forward by 32 complete rows.
That area is zeroed, physically separate from real inputs,
real outputs and the producer drain. Adding the same
row and panel calculation there stays inside the allocation.
A later successful check cannot reset a failed issuer's base.

An earlier acquire means a timeout can affect the final
copy of the current row. That copy may already use the zero
area. The failed slot's data are discarded. The issuer must
still observe the final arrival and give the old row back.
The ordinary product replay is therefore essential. On
failure, all pending work joins the stream as before, the
host observes the sticky retry word and that entire bundle
is recalculated from the original input descriptor before
emission. A second queued slot has its own check. The pointer
is not reused across launches.

## Work preserved from the previous schedule

Both pairs still use all 132 blocks. Each producer or reader
set has four complete tile rows and two additional blocks
covering another row every eight visits. The two products
swap roles at the boundary between the pairs. The fourth
grid for projection still runs the last two blocks on a
separate stream and joins before digest generation. Counters
remain unique per row for all eight pages and are reset
between the pairs only after every producer and reader has
finished. All ordinary bundles, the initial bundle, short
ranges, graph recovery and CPU suffix logic are unchanged.

## Development evidence

I tested 47 variations of the reader path in CUDA 13 compile
probes. Eleven survived the screen for register use, spills,
extra warpgroup warnings and parity of quantization sources.
Among the surviving forms the pointer version with the
earlier return had a shorter static instruction sequence in
both square grids. A matching form with the old projection
split had the same static size. The current version uses the
longer first commit as in 3d0960da. Static instruction counts
alone cannot rank the two.

* Both toolchains reproduced 36 of the parent's 41 kernel
  bodies exactly. The five containing an activation reader
  have six fewer static shared loads each. The total static
  size of the seven paired kernels went from 16184 to 16032
  instructions on CUDA 13 and from 16448 to 16336 on CUDA 12.
  Both still contain 336 matrix instructions in those bodies.
  The original 1536 multiply and add source pairs and 1280
  paired source pairs passed the parity check. There are no
  spills. CUDA 12 retains two compiler warpgroup warnings
  for the projection paths and CUDA 13 reports none.
* The ownership test covered 540672 tiles, 8650752 K steps
  and all 35 square-cluster permutations. Two dependency
  graphs modeled the new step 13 wait and required the final
  arrival before the row return and the new first request.
  They include the [additional projection loads](projectionedges.md).
  Both drained 90849792 vertices, with 166526474 edges in
  the first pair and 168016568 in the second.
* A separate test of the actual input switch checked both
  success and failure at each possible read handoff. In
  526336 cases, 263168 forced misses and 25877672 activation
  transfers, it checked that a failed reader stayed on the
  zero area, that the last step used the intended source and
  that the old row was still released after the final copy.
  Six damaged versions failed as expected. The uneven
  scheduling model also passed 360 traces with forced
  recoveries in 350 of them.
* Replaying packed signed input and weight bytes in a CPU
  model gave identical values to direct row-major arithmetic
  on 53150220288 products, 12976128 quantized bytes and
  25344 projection outputs. It caught thirteen injected
  faults. The separate reduction test checked all 830472192
  contributions to an eight-page bundle.
* The host code linked to a CPU stand-in for CUDA calls
  passed nineteen scenarios per compiler. These included
  resource failures, missing concurrency, simultaneous
  pending retries and strict emission order for 5005715
  logical units per scenario. The models check progress and
  data dependencies under explicit assumptions. Only the
  official device run measures the actual schedule.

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
