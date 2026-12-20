# Sharing complete rows between two dense products

## What the public results changed

The 3d0960da entry by 0xChqrles reached 1276.167 TOPS. I
compared the published source tree with the official artifact and
read the explanation of both layer pairs. On this account, splitting
the main grid into two groups of 56 in 1c7edbf3 reached 1214.092.
The seven-row experiment in 98d1375c reached 1226.525. Computing
the input product with the first hidden layer in 6834b6a6 reached
1066.127. The difference worth revisiting is that 3d0960da shares
the work over all 132 blocks. Every SM can contribute to one of two
products of equal size. The middle and side blocks complete the
same rows as the squares.

My starting point is f135229d at 1261.065. Replacing just the
multicast or retirement pattern in c77d3a7c, 24da69d7 and
520e8e06 produced 1258.635, 1259.625 and 1255.931. The smaller
static instruction counts in 520e8e06 did not translate to a speed
gain in the official measurement. Those changes are absent here.
The hypothesis is that reducing the lifetime of intermediate global
activations can save memory traffic. Whether those activations
actually remain in L2 under load needs measurement.

## Schedule

Use the parent for the separate input product, the first bundle,
partial bundles and fallback. For later complete eight-page
bundles with the 16-block clusters available, use three grids
of 112, 8 and 12 blocks to run the first two hidden products
together. Only this first pair is enabled. The third product and
the final product with the projection use the ordinary kernels.
First and partial bundles take the existing paths regardless of
input data. There is no change to the host suffix calculation.

I adopted the 66 plus 66 assignment, two generations of storage,
delayed publications and overlap of reads of the counters with
matrix work from the 3d0960da design. I wrote the mapping and
dispatch around the f135229d kernels. These retain the alternating
weight senders, stagger at step 15 and the placement search using
real activation reads. There is no fixed initial lag. The first
readers wait for the real first row. The placement selector compares
35 routings in a warm sweep followed by five measured sweeps.

The low 64 logical ranks do all sixteen columns of four rows
per visit. The next 48 ranks do the second product for the first
twelve columns. Eight middle blocks take columns 12 and 13.
Four pairs take columns 14 and 15 for those same rows. The last
two pairs take a separate row over eight consecutive visits,
one pair per product. The tile row in a page is four times the
visit modulo 256 plus the row in the band, or 1024 plus the
eight-visit group modulo 32. In 2048 visits every page sees
exactly 1056 rows of sixteen output tiles. A regular block keeps
its weights and bias across visits. A supplemental block changes
columns and bias banks and can retain the first two activation
slots within a group of eight. Each tile still computes all
4096 terms. The live intermediate rows use 6 MiB plus 1.5 MiB
before padding and drain storage.

## Ownership and memory ordering

Each of the 8448 rows in the bundle has separate publication
and return words. Clear both arrays on the origin stream before
each launch group. Issue generic vector stores to the intermediate
ring. At step 2 of the next visit each producing warpgroup joins
its 128 threads before a lane adds one with GPU release scope.
The final visit publishes explicitly. A supplemental writer
publishes only after completing all eight visits. The acquire
target is 48 for a regular row or 6 for a supplemental row.
The atomic increments form the observation chain described by
the PTX memory model. A proxy fence separates that acquire from
the asynchronous global reads.

The first read waits before issuing any activation copy. Each
subsequent acquire starts at step 14 of the preceding visit
when the next visit begins a new row. The reader sends one
return per block at step 15 after the final ready barrier has
completed. At that point subsequent matrix work only reads the
shared copy. A producer checks for all 16 or 2 returns at step
13 before issuing the final ready arrival and before starting
the next stores to the reused slot. Its preceding publication at
step 2 must remain earlier than this check. Moving publication
behind that check created a cycle in the CPU model.

## Scheduling failure and replay

A launch completion event orders dispatch. CUDA does not promise
that separate grids run concurrently. All inter-grid waits check a
real counter, stop after at most 65536 attempts and consult a shared
retry word every 32 misses. The first expiration sets the word.
A missed input switches that block to zero-initialized disjoint
storage. A missed return permanently redirects the block's writes
to a different region and suppresses further publications. The
final ready arrival carries that decision to the storing groups.
Dummy reads and drain writes cannot alias each other. Every group
still completes the same local barriers and issues each required
local transfer.

The destination bank is independent of the source for the entire
bundle, even when one grid finishes before another starts. This
costs eight additional 792 MiB pages. The exchange allocation
includes 44 padded and reserved rows in total, or 33 MiB, plus
two arrays of 8448 counters and a separate retry word per pending
slot. The digest pass clears partials as usual. The stream copies
the slot's retry word to pinned host memory. The host checks it
after completion and before emitting any digest. On failure it
disables the paired path, reruns the whole bundle through the
ordinary products using the same input slot, then synchronizes
before emission. Any other pending slot retains its own retry
check. Allocation, occupancy and graph setup failures can select
the established fallback paths.

## Development checks

* Compiled with CUDA 12.8.93 and 13.4.92. All 34 previous device
  bodies matched f135229d within each toolchain. The three added
  kernels have zero stack and local usage. CUDA 13 reports 166,
  164 and 167 registers for the square, middle and side grids.
  The original 1536 multiply and add source pairs and 640
  additional pairs passed the register-parity check.
* The coordinate checker tested both orientations, 540672 tiles
  and 8650752 K steps. It caught 12 injected faults. The placement
  suite tested all 35 routes and 210 timing cases. The original
  cluster credit, descriptor and retained-slot tests still pass.
* The dependency model represented 90849792 vertices and
  166259788 edges for the first pair. It drained without a cycle
  or a count mismatch. Changes to publication order, a missing
  publication and an extra return were detected. A second
  simulation exercised 360 schedules of individual rows across
  both orientations. It included 350 forced recovery cases and
  checked 66323088 actor steps. Five damaged versions were
  rejected. These models check ordering and ownership under
  their stated assumptions. They do not model hardware timing.
* A signed-byte replay sampled three activation rows per tile at
  the start, across a page transition and at the end of the grid.
  It reconstructed shared payloads from global layouts, including
  the two slot reuses and bias banks. For the first pair, 8448
  tiles, 26575110144 signed products and 6488064 quantized bytes
  matched separate row-major arithmetic. All 3244032 sampled
  second-layer bytes matched in the output pages. Across both
  orientations the model caught thirteen injected faults.
* I ran the compiled host code with CPU stand-ins for CUDA calls
  in 16 scenarios per compiler. Each covered 5005715 logical units
  including a 4194304-unit request and the upper range boundary.
  The healthy run paired 44 bundles and used 11 ordinary bundles.
  Forced retry of two queued bundles replayed both in order.
  This checks the launch and recovery logic with simulated
  completions. It cannot certify GPU execution.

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
Staging reproduced all 37 kernel bodies with 12.8.93.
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
