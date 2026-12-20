# One writer signal with an early reader return

## What the public results motivate

I started from all twelve files in 5da2634a. Its publication
change gave 1266.719 TOPS. With the earlier reader return in
3302f964 this account got 1266.678. The difference is only
0.041 TOPS and the corresponding official medians are about
0.23 ms apart in a seven second call. Neither result supports
choosing between the two changes on its own. Both were above
their 1264.139 parent ba884d06. This is a joint test with
one implementation adjustment to fit the register budget.

The 1276.167 TOPS submission 3d0960da by 0xChqrles motivated
the two-layer handoff, the position of the reader's last
release and the projection grouping. I retained the timeout,
separate storage and full retry from the paired workers here.
The two prior experiments with fewer concurrent blocks were
1c7edbf3 and 98d1375c. The exchange in bedcf080 covered all
132 blocks. I kept its rectangular arrangement, with the
extension to the second pair in ba884d06. The alternate cache
policy in 3011990a measured 1260.807. This run keeps the
parent cache policy throughout.

## Balance the two sides

A group of 66 blocks writes the intermediate activation and
66 read it. Each set has 64 stationary columns and two
supplemental blocks which take eight visits to cover sixteen
columns. The assignments reverse for the second exchange.
The two projection blocks that read the supplemental row
are in their own grid. The four grids join before digest
generation. The global publication count is per logical
row of 192 output vectors, independent of the mapping of
the seven square clusters to block indices.

Each producer completes the previous output stores before
the second step of its next visit. Only the first warp
waits at barrier 5 and the other eleven arrive without
waiting. The first lane releases one publication. On the
last visit the same operation runs after the final stores.
The reader needs sixteen publications, or two on the
supplemental row. Barrier 5 stays separate from the
within-cluster release gates and the delayed work in the
third warpgroup.

Each reader's issuer observes the next row at step 14,
after requesting the last transfer for the current row.
The acquire sees every contributing release. A proxy fence
precedes the next asynchronous transfer. The completion of
the last transfer at step 15 lets the issuer release the
current global storage, then immediately issue step zero
for the next visit. Other warps may keep using their local
copy. Each shared slot still has a separate retirement
before reuse, including the deferred projection work. On
the last hidden layer, the first step of a four-step group
issues eight matrix instructions together. The final step
retains a split commit.

## Fit the combined implementation

Directly adding the step 13 acquire and the live 64-bit
pointer from 3302f964 produced a 16-byte stack frame with
12 bytes each of spill stores and spill loads in the square
projection kernel on CUDA 13. Holding just the displacement
in rows and letting the compiler fold it into the address
makes the combined loop fit. The normal displacement is
zero. A missed acquire changes it to 32. No successful
handoff can undo that decision during the launch. The
displaced rows are initialized and disjoint from both live
rows and the private output space for failing writers.

Because the check now falls after the final request, a
miss first affects the *next* visit. The current row is
released as usual after its last read. As in both direct
parents, a failed bundle is never emitted. After every
stream joins, the host checks the retry flag, falls back
to the unpaired schedule and repeats the whole bundle.
Pending work in the other slot has its own check. Initial
and partial bundles use the original path directly.

## Checks before the device run

* Of 34 compilation probes on CUDA 13, eight had zero local
  stack, zero spill traffic, correct source parity and no
  extra warpgroup warnings. The chosen form ties the step 4
  publication variant for the shortest total static length
  among them and keeps the earlier step 1 publication.
* The complete builds retain 36 of the 41 kernel bodies
  byte for byte from 5da2634a. Across the seven paired
  kernels the static length changed from 16224 to 16200
  instructions on CUDA 13 and 16496 to 16488 on CUDA 12.
  Both lost 30 shared loads. The main square kernel for
  the first pair actually gained 16 instructions. Shorter
  code overall may still cost time where it matters most.
  Both retain 336 integer matrix instructions in the paired
  kernels, with correct source parity in 1280 multiply and
  add operations there and 1536 in the ordinary kernels.
  CUDA 12 retained two compiler-inserted warpgroup arrivals.
  CUDA 13 reported none.
* A dependency model checked the producer arrivals, the
  step 14 input check and the order of the final read and
  next request. It includes the additional projection
  loads in [the edge correction](projectionedges.md).
  The graphs each drained 90849792 vertices and contained
  166789510 and 168279604 edges. Forcing all warps to
  wait at the odd producer step gave a cycle with 1387784
  vertices blocked in the 32-visit control. This is why
  the split barrier matters.
* The extracted row-switch code passed 526336 cases with
  263168 forced misses. It checked the source of 25877672
  activation transfers including 8626730 redirected copies.
  Six damaged versions failed. A separate simulation passed
  360 interleavings with uneven progress, including 350
  recoveries. Ownership checks covered 540672 tiles,
  8650752 steps and all 35 cluster permutations.
* The independent signed product replay covered 53150220288
  products over both pairs. It matched 12976128 quantized
  bytes and 25344 projection outputs and rejected thirteen
  injected faults. The separate reduction test tracked all
  830472192 writes to 51904512 outputs.
* The compiled host code with CPU stand-ins for CUDA passed
  nineteen scenarios on each compiler. It checked 5005715
  logical units per scenario, including two occupied retry
  slots and leading and trailing partial batches. These
  are tests of the specified schedule and data, with no
  timing inference from CPU emulation.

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
