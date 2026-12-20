# Alternate vector broadcasts with integer resets

## Reason for the experiment

The paired projection in 114c2f42 reached 1268.775 TOPS.
The later row transfer in 79f96615 reached 1269.976 TOPS.
That gain is small relative to the spread of the measured
calls and the two used different seeds. For this test I
went back to 114c2f42 and only changed how the next
accumulator array is initialized in the paired grids.

The 1276.698 TOPS submission 11ae5021 by akki-rock05
alternates a common shared vector with scalar moves and
logic operations. I checked the public source at commit
4bbf1f49921772d0bfc777bd01310c9174b61226 from run
50644944351. Its result also reflects changes to waits,
row counts and projection. My earlier resetloads.md
study on a different worker at 310 W initially found a
loss of 0.72 percent with 32 volatile vector reads.
The longer paired repeat then gave a change of only
+0.025 percent with a standard error of 0.058 percent.
That study did not compare the mix below on the paired
400 W grids or the associated direct projection.

## Shared word and register lifetime

Thread zero writes four identical words, each 0x00140000,
at the last aligned 16 bytes of the existing 231488 byte
shared region in each block. This follows the 8 byte
projection barrier and the separate retry state. It is
before the cluster rendezvous. No other access writes
that vector, including a retry or the later asynchronous
load of 8192 projection weight bytes into a panel.
The shared allocation and occupancy requirements stay
the same. The initial register assignment stays scalar.

In the ordinary epilogue each lane consumes 128 words
as four groups of eight pairs of two rows. For even j
both rows have to use their old values before a single
vector load can define the next four words. For odd j
the two words per row use the scalar path. Its 0xcc
truth table passes the middle operand unchanged, which
is the same constant. This gives 16 vector instructions
and 64 scalar destinations per thread and visit.

The projection has a different lifetime. It keeps the 32
scalar assignments following the warpgroup commit. After
the wait, each of the 16 reductions is paired with six
assignments. For the even reductions a vector initializes
the first four and a pair of instructions sets the last
two. Odd reductions keep all six scalar assignments. Each
vector reads the same aligned shared address and writes
four individual registers.
All terms and partial addresses remain unchanged.

## Why make the shared read volatile

I compiled twenty combinations of masks and compiler
memory clobbers and twenty more variants with volatile
PTX loads. On the alternating mask, using volatile inline
assembly alone left ten static vector loads across the
seven paired entries, matching the ten initial stores.
The assembler can keep one vector and move the values
into other registers. With ld.volatile.shared.v4.u32
I counted 144 loads at offset 0x38830 and the same ten
stores. I checked every entry separately in both compiler
versions. This count includes mutually exclusive paths.

In CUDA 13.4.92, the main opening entry shrank from
3168 to 3088 static instructions. The main closing entry
went from 3224 to 3168. The sum for all seven entries
fell from 15656 to 15288, and from 15944 to 15568 in
CUDA 12.8.93. All 34 other bodies matched the control in
each build. Both builds retain the same 336 static matrix
instructions in these seven entries. The counts do not
predict whether this wins. A shared load needs bandwidth
and its dependencies could delay the next product. The
ordinary and projection paths may respond differently.

## Local checks

I extracted the loops and checked both lifetimes with
an independent scalar model, including the logic truth
table, source alignment and the point at which each
destination is ready. This covered 3440640 writes and
322560 vector reads. Eight injected faults were caught.
The schedule checks covered 540672 hidden tiles, 8650752
K requests, 35 cluster layouts and 1073152 retained
panel pairs. Event graphs for both traversals drained,
each with 90849792 vertices and 131584 publications
and returns. The queue checks covered 360 interleavings
including 350 recoveries.

I compared 53150220288 sampled hidden scalar products,
12976128 quantized bytes and 103809024 projection
products across 16896 tiles. Fifteen injected faults
were caught in that replay. Independent projection
tests cover all 51904512 partial addresses and verify
the final order over twelve lengths. The host checks
exercised nineteen launch and fallback cases per build.
These tests can check the intended mapping, transfers
and arithmetic. The device schedule and power impact
require an official Yukon run.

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
