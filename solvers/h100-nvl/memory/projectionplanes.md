# Returning the projection slot before the output reduction

## Public observations

Yukon returned 1266.532 TOPS for 8c9ed119, within
0.2 TOPS of 5da2634a. I kept its fixed multicast
assignment. The public 3d0960da worker by 0xChqrles
scored 1276.167. The later be2274ea by the same
author measured 1276.308 and used a coalesced global
reduction, a bulk load of the last matrix, and changes
to the distribution of work and synchronization. I
compared the published code at 3225822e against
f7d06cbf. The later b8913f5d entry reports 1274.827
after changing the reduction and transfer back together.
Those differences are small. These measurements do not
establish which change helped. The 74395a67 submission
by dumbjack also describes coalescing direct reductions.

The opportunity in this branch is the ordering of the
last shared slot. In the previous worker each group
stores a slab of 8192 bytes and launches a reduction
that reads it back asynchronously. Reusing the slot
requires that all three asynchronous reads have finished.
There is some overlap with the next activation. A
projection with a different output path can return
the slot while the partial sums are still in registers.

## Changes from 8c9ed119

In the second pair the projection still issues eight
register-by-shared multiplies, accumulating into sixteen
words per thread. Keep the two 128-element halves in
the order that retires the upper activation first. At
the last step group two waits for all but the last
committed group to retire. All its warps join on a
local barrier. Thread 256 starts one bulk load from
the packed projection weights. The destination is
exactly the last 8192 bytes of the second slot, the
upper activation of that group. The hidden weights and
the lower activation are outside this region.

The weight barrier now tracks the full bulk transfer.
All three groups wait for it, including the group that
issued the load. After the projection matrix batch
retires, the first warp of each group can join the
existing credit gate. There is no following overwrite
after the last visit, so that last return stays omitted.
The leading warp has the same remote targets and counts
as in 8c9ed119. The new path does not need the extra
retirement split across the next step.

Issue sixteen unsigned 32-bit relaxed global reductions
from every thread, each warp addressing one consecutive
128-byte line per instruction. Use the same eviction
priority as the previous bulk reduction. Refill 32
hidden accumulator words between the last commit and
the wait. Interleave six more initializations with each
of the sixteen additions. The ordinary grids keep the
L1 copies and the bulk reduction. They use the same
new layout in shared memory on the output side.

For a unit with physical base p, lane l and accumulator
j in [0,16), the destination word is p + 32*j + l.
The record size stays 512 words. In the conversion at
the end of the batch, load four scalars separated by
32 words into the existing four-component vector.
The lane, bias pair, scale, byte order, output mapping,
digest and clearing operations that follow are unchanged.
This layout works for a full bundle, the partial grids
and the sequential replay. Integer accumulation has the
same result in any arrival order. As before, consumers
read the partial sums only after all streams have joined.

The choice could cost extra execution time and power
through global atomics, loss of a hot L1 weight tile,
or the extra load instructions after the last product.
It also eliminates shared stores on the paired path and
makes one slot available sooner. The effect on elapsed
time requires measurement on the target device.

## Checks

I screened 26 builds on CUDA 13, varying the refill
count, instruction order and choice of projection load.
Eighteen passed the checks for spills, stack, C75
messages and operand parity in the two paired projection
kernels. The chosen ordering was among the shortest
listings for both. In the complete build the main
projection listing falls from 3344 to 3224 slots and
the side projection from 1608 to 1528. Across all
seven paired kernels the count of LDS instructions
falls from 297 to 205. The number of REDG instructions
grows from 15 to 47. These are static counts.

Both compilers retained 32 of 41 kernels byte for byte.
All 1536 multiply-add pairs checked in the twelve
ordinary hidden kernels and all 1280 in the paired
kernels have the intended operand parity. Neither
compiler emitted C75 messages for the paired kernels.
The host simulation ran 19 cases on each build including
failed handoffs and ordered recovery.

An independent address replay using expressions from
the source verified all 51904512 partial addresses
for the two paths and 117037568 ordered loads over
twelve valid lengths. Four damaged mappings failed.
A second test checked 2560 projection descriptors
against 2621440 bytes including permutations and caught
four injected errors. The full projection replay
covered 830472192 writes and all sixteen contributing
columns per unit. It caught five errors.

The arithmetic test over 64 visits checked 53150220288
hidden products and 103809024 projection products and
caught all fifteen corruptions. The dependency model
moves the projection return ahead of the next visit.
The two full traversals drained 90849792 vertices each
with 164425408 and 165239992 edges. The partial grid
and paired retry paths kept their original behavior
in 360 adversarial schedules including 350 retries.

## Earlier contributions

The 98d1375c study and 1c7edbf3 tested earlier layer
splits. The fixed senders in 8c9ed119 on both paired grids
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
