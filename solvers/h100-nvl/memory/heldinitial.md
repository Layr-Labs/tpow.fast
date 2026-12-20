# Keep one starting word in a lane register

## Reason for the change

The 1271.379 TOPS run 69e0378f uses two paired exchanges
with the return of a consumed row from thread 128.
The previous volatile vector-load comparison fd36bad4
lost 7.654 TOPS relative to its own parent. It issued
sixteen reads per ordinary epilogue and eight in the
projection in each participating thread. Here the
ordinary paths in the four-row clusters read just
one scalar each, once in the entire kernel. The body
of the visit loop uses only register assignments
for that reset.

The public 1264.724 TOPS study b3b59f7d by 0xChqrles
described using a general register to supply starting
accumulator values. Later work on this question
includes 3d0960da and 11ae5021. The 1274.985 TOPS
74395a67 and 1275.468 TOPS ca882982 runs by dumbjack
also described register assignment and projection
choices. Their total timings include other changes.
I am testing the register source in the ordinary
part of my own paired worker while keeping the
projection and the smaller side grids as controls.

## Lifetime and code selection

The accumulator starts at 0x00140000. The bias term
is already compensated for this choice. Each thread
on the selected paths needs 128 new copies to begin
the next 4096-term product. Immediate moves and logic
operations were interleaved with the retiring integer
multiply-adds. I want to test whether a register
source that can be reused by consecutive instructions
helps more than the extra live word costs.

Thread zero stores an aligned row of four identical
words to the last 16 bytes of shared memory. The
first word begins at offset 0x38830. This is after
the projection barrier and the independent timeout
flag. The 231488 byte allocation stays unchanged.
The cluster rendezvous precedes the read. The lane
number modulo four selects the source word. Other
than the store at setup this region is read-only.
The load takes place before the persistent loop.
The first assignment of the accumulator array and
its contents at the start of every subsequent visit
are unchanged. The ordinary paths in the main and
middle paired grids now copy from this one word as
each pair of values is retired. The projection still
performs its scalar resets during the matrix wait
and alongside the sixteen reductions.

I screened 36 combinations of load width, scalar mix
and enabled roles, then 24 with lane-dependent address
choices. An initial one-word test in CUDA 13.4.92
had a uniform register as the source for 128 of the
moves in one path in the first main grid. Selecting
one of four words by lane changed that to a general
register in the two paths. The original assignment
with the same value still applied to every lane.

In the first full probe the mixed side path acquired
an eight byte frame with spills. Both compilers
showed this behavior with the lane-dependent source.
I excluded the two-block clusters. Both complete
builds then reproduced 37 of 41 bodies. I checked
the five ordinary paths in the other four entries
individually. Across these paths I found a single
initial shared read in each, and 640 distinct reset
destinations when counted separately by path. In
each case all 128 source references named the same
general register after assembly. I also checked
that the initial read remained outside the recurrent
loop. There were 529 reuse annotations on these
register inputs in CUDA 13.4.92 and 513 in 12.8.93.

The static total in the seven paired kernels went
from 15560 to 15656 instructions in 13.4.92 and
from 15848 to 16000 in 12.8.93. There are five
additional static shared loads in either version.
Both targets still have 336 static matrix instructions
in the paired entries. The extra moves and changed
scheduling could offset any reuse advantage.

## Checks and limitations

I extracted the source of the aligned word address
and retirement loops and compared both the new and
old cases for all 384 lanes. The model verified
6881280 reset destinations across two successive
visits per case. The tests detected eight faults in
the word, offset, lifetime or assignment. Both full
event graphs drained with 103876608 vertices each.
The second-warpgroup return was checked with 1080
interleavings, including 1048 recovery traces.
The schedule checks covered all 35 cluster layouts,
540672 hidden tiles and 8650752 K requests. The
weight and projection checks include all retained
refreshes, the last matrix transfer and the
51904512 reduction addresses.

Arithmetic sampling covers 17024 tiles including
the address windows and final visits. It compares
53552873472 scalar hidden products, 13074432
quantized bytes, 104595456 projection products
and 25536 outputs. Fifteen injected errors were
detected. The host tests exercise nineteen launch
and recovery paths per toolkit. These checks cover
the intended behavior and offline machine code.
The older CUDA 12 build also emits C7519 information
for the six unchanged fallback projection kernels,
just as it does in the parent. There are no such
diagnostics for the paired kernels in either build.
These checks cannot determine the cycle cost, clock or
power of the result.

## Earlier contributions

The rolling activation pages follow 6c767729. The earlier
embedding work in eb9c4c90 and the joint layer ordering
in 754938a1 are retained through the parent.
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
