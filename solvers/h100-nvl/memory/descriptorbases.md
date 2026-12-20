# Place the four activation descriptor bases before the paired loop

## Selection from the compiler screen

This candidate starts with our 1274.045 TOPS
[da6f8092 submission](https://github.com/Layr-Labs/tpow.fast/actions/runs/50669818495).
I changed one file, layer_flow.cuh. The main and middle
paired grids use the weight senders from 8c9ed119 and
the input return and reuse placement from 69e0378f and
ce010fd7. The activation and weight layouts stay fixed.
The earlier work on descriptor arithmetic is in campaign.md.
The independent grids of this worker already separate
some of the descriptor preparation from the tile loop.
The paired grids compute the low parts from a common
activation base and weight base.

I compared the public 04e7c838 code of akki-rock05 with
the promoted 3d0960da by 0xChqrles and our existing
implementation. The 1277.696 TOPS run of 04e7c838 has
a shuffle option on the independent path. In the paired
paths I saw the common base plus stage and K32 substep.
This prompted a compiler screen of the paired paths.
Neither public result isolates the descriptor arithmetic.

The goal is to reduce repeated transfers from general
registers to uniform registers without increasing local
memory use or changing the tensor issue order. Only
some of the loop values are common across lanes. The
activation base depends on the warpgroup and the weight
base is common to the entire block. Hoisting too much
into registers can increase the live set and make the
choice worse on the 384-thread blocks.

I compiled 24 cases, including equivalent source
spellings and the final simplified case. The first
set tried two 64-bit bases, two 32-bit bases, four K32
offsets and all eight positions of a K256 stage.
The second set used explicit scalar moves on one,
two, four or eight offsets for the activation, weight
or both. I kept the ordinary and projected variants
of the 4 by 4 kernels in the first compiler screen
and checked spills, register counts, inserted waits,
accumulator placement and the repeated code. Holding
the full 64-bit bases was especially costly and led
to spills. Keeping eight low parts from both operands
gave a shorter static span on one measure, but also
511 uniform move instructions in the selected regions
compared with 439 for the four activation bases. I
selected the latter to test.

## Exact change

One block uses two shared stages of 114,688 bytes.
The first activation half begins at zero and the other
at 90,112 bytes. Each half contains three 8,192-byte
warpgroup regions. The four successive K32 pieces
within each region have low offsets of 0, 2, 256 and
258 in 16-byte units. Compute those four values once
including the per-group base. An inline 32-bit move
preserves the separate expressions for compilation.
Use the same stage and half offsets inside the issue
loop. Preserve the reversal of halves on the projected
product and the high bits encoding the layout. All
weight descriptors and the projection use the original
source expressions.

There is no change to physical transfers, the held 128
byte refreshes, the handoff thresholds, input or output
addressing, host schedule, mathematical operations or
failure handling. The activation storage is a four-row
band as before. The short ring and the two large banks
retain their original sizes.

## Compiled results

In the two large paired kernels I found the four backward
branch spans covering 32 static 64 by 256 instructions
each. I checked the count over each of those same spans in
the parent. Totals include code on conditional paths. They
are counts in the binary, not dynamic issue measurements.

| Compiler | Worker | Instructions | R2UR | UMOV | UIADD3 |
|---|---|---:|---:|---:|---:|
| 13.4 | da6f8092 | 3019 | 297 | 409 | 280 |
| 13.4 | four bases | 2891 | 235 | 439 | 286 |
| 12.8 | da6f8092 | 3120 | 306 | 407 | 278 |
| 12.8 | four bases | 2995 | 238 | 440 | 286 |

The full builds keep the other 34 kernel bodies identical
under both toolkits. The seven paired variants have no
local stack, spill traffic or new warpgroup warnings.
I also traced the source of all 640 ordinary reset
values on the five paths that use the held positive
word. In the three large-grid writer paths I checked
the selection of thread 128 for the acquire loop.

## Host verification

I extracted the new offset and descriptor expressions,
replaced the explicit bit-preserving move by an assignment
and evaluated both half orders for three warpgroups at
all 30 origins on a 1,024-byte boundary where the 231,488
byte allocation fits in the 18-bit descriptor range.
The reference calculates the byte position first. All
23,040 descriptor pairs matched. The test additionally
checked 7,864,320 individual byte addresses against the
layout functions for both operands at origin zero.
It detected eight deliberately changed variants.

The 35 placement tests and the paired enumeration cover
540,672 tiles, 8,650,752 full K steps, 65,800 peer
relationships and 320 slot owners. Twelve negative
controls failed. The expanded graphs for the two pairs
had 103,876,608 nodes each. The 177,683,420 and
178,497,948 edges showed no cycles or count errors.
A queue test covered 1,080 traces with 1,048 recoveries.
A separate arithmetic replay compared 53,552,873,472
signed products, 13,074,432 intermediate bytes,
104,595,456 projection products and 25,536 final sums
over 17,024 tiles, catching fifteen injected faults.
Projection mapping and readback covered all 51,904,512
partial words and 117,037,568 loads at twelve lengths.
I ran the compiled host dispatch code from both toolkits
with simulated CUDA operations in 19 scenarios and five
negative controls. These tests give no measured speed
or device-level synchronization result.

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
