# Use the held starting word in both projection kernels

## Why test the projection separately

I started from all twelve source files of 66d5e713,
which reached 1272.455 TOPS on our account. It used
the independent input return of 69e0378f. In addition
each of the five ordinary paths in its main and middle
paired grids read one word at startup and used it for
the next accumulator values. The code in both paths
with the final projection retained the earlier split
of 32 early assignments and 96 in the reduction loop.

The 1275.468 TOPS result ca882982 by dumbjack prompted
me to revisit this split. I checked the ten top-level
source files of commit 2281309c60368d0abf65463f7fca73a25ce1e327
from public run 50649094240. That worker set 80 early
assignments with the coalesced projection. It also
changed the final transfer of work from the sweeping
blocks and the way projection weights are fetched.
Its overall timing cannot isolate the assignments.
The public 74395a67 by the same author also described
the 80 split. The earlier 11ae5021 by akki-rock05
used 32. The earlier results in heldinitialresult.md
and alternatevectorsresult.md influenced the choice
of register source.

I kept the same input return, placement, panel order,
weights, column assignments and counts of 2049 ordinary
and 2016 sweeping visits as in 66d5e713. The projection
still uses the 8192 byte bulk transfer, the 16 direct
coalesced additions and the coalesced readback. The
fixed pair of weight publishers in the four-row grids
comes through 8c9ed119. The single startup read uses
the same end of shared memory that we tried with the
larger reads in fd36bad4.

## Register lifetime

The code changes are confined to layer_flow.cuh
and tpow_solver.cu. I enable the existing shared
initialization for the two projection paths as
well as the five ordinary ones. The selected lane
address uses the last 16 bytes of shared memory.
All four words equal 0x00140000. The existing
barrier precedes the read. The first visit gets
the initial offset in the usual way. For subsequent
visits an inlined argument supplies the one word
that the thread loaded before the persistent loop.
The source is independent of every partial result.

The new upper interval of the 128 assignments is
48 through 127. In source order these follow the
projection commit and precede the wait. Positions
zero through 47 use three assignments per reduction
after the wait. This fills the entire array once.
The projection uses separate registers for its 16
partial results. The setup of the next accumulator
has no data dependency on those results. There is
still an explicit wait for the full projection
before reading its output or releasing the slot.

## Compiler comparison

I compared 26 source variants with CUDA 13.4.92,
varying the split in steps of sixteen and comparing
the register source on either, both or neither
part. Moving 96 assignments to the first loop
caused C7512 diagnostics about matrix instruction
serialization. I discarded these four builds and
checked six register-source candidates with the
second compiler.

The instruction order differs from the source
order. In the main projection on 13.4.92 there
are 33 reset moves before the first projection
matrix issue, 47 between the first and last
issues and 48 after the first global reduction.
On 12.8.93 these counts are 35, 45 and 48. Both
builds of the two-block tail also show 35, 45
and 48. This agrees with the intended number of
early assignments but does not establish that
they are hidden by the projection. Longer gaps
between issues could hurt.

I traced all seven starting words to 896 static
reset destinations in each build. Each came from
the general register loaded during initialization
in its own path. The initializations in the five
ordinary paths match the parent. There are two
changed bodies in each 41-kernel build. On 13.4.92 the main projection entry grew
from 3216 to 3224 static instructions and the
tail grew from 1520 to 1568. The paired kernels
have no spills or serialization warnings. The
older toolkit still reports C7519 information on
the six unchanged fallback projection kernels.

## Checks

A test extracted the three sets of reset indices
from the actual functions. It checked the shared
addresses for every thread, every old destination
read and every new assignment on two visits over
35 layouts. There were 10321920 assignments,
26880 starting reads and 13762560 word checks
including a second check of the projection. It
caught all twelve injected faults.

The two full handoff graphs drained. The queue
simulation ran 1080 schedules including 1048
recoveries. The address replay checked 830472192
partial writes. The independent computation on
17024 tiles verified 53552873472 scalar hidden
products, 13074432 quantized bytes, 104595456
projection products and 25536 outputs. It caught
all fifteen mutations. Both host builds also
passed nineteen cases covering graph launches,
the ordinary dispatch and recovery after a
forced failure.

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
