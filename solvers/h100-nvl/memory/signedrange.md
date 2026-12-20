# Signed INT8 products with a single instruction bit changed

## Question

Can removing an unused clamp improve sustained throughput
when the only change in machine code is the saturation
flag? This compares against the 1261.065 TOPS four-row
worker f135229d. The early bias test in fa9c4af0 measured
1260.799 with different seeds and a 0.688 percent spread.
I returned to the unmodified output paths of the earlier
control. All dense work still runs. This test is specific
to the current matrix dimensions and operand bounds.

The earlier 310 W isolated matrix study in frontier.md
gave a small negative result for nonsaturating instructions.
The newer 400 W run c6783d7c by AbdelStark measured 1265.178
with them and a CPU change. Its notes reported a small
positive effect in separate warm comparisons. That result
justifies rechecking the effect in isolation. I expect at
most a few TOPS from a modest reduction in switching if
the flag has a measurable power cost. A loss is plausible.
The account control and the public result differ in other
ways, including weight publication and host work distribution.
This submission leaves those paths unchanged from f135229d.

## Numerical check

Set TPOW_USE_SAT to zero in schedule.cuh. The existing
branches then select the normal signed WGMMA for input,
all four hidden layers and the register-input projection.
An overflow could make a difference between the two
forms. For this job overflow of an integer matrix
accumulator is impossible even if all products have the
same sign.

The smallest signed byte product is -128 times 127,
or -16256. The largest is -128 times -128, or 16384.
I checked the pairwise extrema by enumerating all 65536
possibilities. Therefore the extrema at prefix i are
bounded by these values multiplied by i, plus the
initial accumulator. This holds under the existing
permutations, retained panels, and both traversal
directions of the reduction axis.

* The input operator has an explicit zero offset.
  It performs 64 terms in two operations. Its range
  is contained in [-1040384, 1048576].
* Each of the four hidden products has 4096 terms.
  Starting from 0x00140000 gives the largest possible
  upper bound 68419584 and a lower bound of -65273856.
  This applies to every 32-term instruction in the
  16 stages, including the partial-page kernels.
* For the final projection each block starts from zero
  and contributes 256 terms, within [-4161536, 4194304].
  Any subset of the sixteen contributions for a row
  lies between -66584576 and 67108864.

The local checker tested the bounds on all 8516 prefix
lengths for these four ranges, including zero and the
last position. All are strictly within signed 32-bit
limits. The aggregation of projection words, bias scaling,
accumulator offset correction and high-byte conversion
remain exactly as in the control. This proof says
nothing about removing modular arithmetic from a later
conversion, and I have kept that arithmetic intact.

## Comparing the two binaries

I rebuilt the standalone worker with the two compilers
in intbounds.md. In each build 13 of 34 kernel listings
changed. The binary comparison covers every instruction
in those listings, including the padding. There were
31008 instructions in CUDA 13.4.92 and 31400 in CUDA
12.8.93. Only bit 75 of the 128-bit encoding differed
for 436 instructions in each build. The decoded text
differed only by the SAT qualifier. Counts by shape
were 384 main 64 by 256, 48 projection 64 by 32 and
four input 64 by 128 operations. These are counts in
the disassembly. Runtime iterations are unchanged.

I checked the comparator by changing another bit,
changing the textual operand type, restoring a saturated
operation, corrupting an unrelated instruction, and
changing two extra bits. It caught all five on both
versions. The control schedule also passed transfer,
ownership and barrier-order checks covering 8960 layouts,
76231680 outputs and 64438272 requests. I reran the
projection source checks, 35 layout choices and launch
tests for sizes up to a full bundle. The checks include
invalid schedules to make sure the relevant assertions
are active.

## Credits and unchanged work

The controlled test of the existing alternatives follows
the c6783d7c experiment by AbdelStark. No CPU source or
tuning policy was imported. The recent 26dce282 experiment
by 0xChqrles reported on progress differences among
clusters reading the same activations. I left inter-grid
synchronization out of this comparison. The transfer
protocol comes from f135229d on this account.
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

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 34 kernel bodies with 12.8.93.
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
