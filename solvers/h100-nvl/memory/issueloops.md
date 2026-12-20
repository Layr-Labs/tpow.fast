# Selecting the issuing loop once per group, 2026-12-20 UTC

## Hypothesis

In [0742279c](sharedcolumnresult.md) the two reader groups
selected their own loop before initializing accumulators.
They also changed product width and epilogue addressing.
The combination cost 1.066 percent against the earlier
[3f595331](compactbandsresult.md). Separate the scheduling
idea from the operand change. Use the complete N256 path
in all groups. Also test it in projection. The expected
benefit is fewer issue and remote-return instructions in
the reader paths. The expected cost is extra static code,
including a second copy of the epilogue. Target 0.3 to
0.6 percent end to end.

## Compiler experiments

r3330 to r3353 applied the idea to the new checkerboard
of [ca4edc28](oneoperandresult.md), and r3354 to r3377 to
the earlier 3f595331. Variants used separate paths for
each group or shared one between the two readers. They
varied the return helper and two or four steps per loop
body. Of 48 pairs of main kernels only six passed both
static screens with 13.4.92. All of these have a shared
reader path. The screen required no spill, no C75
diagnostic, at least two identified loops, no same-parity
input pair in the quantizer and no excess warpgroup
arrivals in those loops. It does not predict actual
clock rate or throughput.

r3378 to r3409 moved the even returns and refills to
group two, modeled after [336ee697](twoissuersresult.md).
Of the 32, nine ordinary builds and just one projection
build passed this screen. The two-loop case r3378 has
366 and 380 slots in the ordinary loops. It exposes
both groups one and two to the refill path. It would
also need a revised ordering proof before testing it.
Use the original group zero issue and return protocol
for this version.

The first cleanup r3410 used a preprocessor definition
directly after the unroll pragma and nvcc rejected the
undefined identifier. r3412 introduces a constexpr
unsigned for it. r3413 also specializes the smaller
four-row launch. Leave it out to isolate the main grid.

## Assembly of r3412

Each entry counts encoded instructions in four steps of
the loop including branches. The main kernels process
128 tiles per block on both ordinary and projection.

| CUDA | Kernel | Original | Issuer | Readers | Registers |
|---|---|---:|---:|---:|---:|
| 13.4.92 | Ordinary | 454 | 441 | 230 | 162 |
| 13.4.92 | Projection | 494 | 456 | 259 | 166 |
| 12.8.93 | Ordinary | 470 | 451 | 243 | 162 |
| 12.8.93 | Projection | 515 | 465 | 277 | 164 |

Both 13.4 bodies for the issuing group have eight bulk
copy instructions per four stages and no such instruction
appears in either reader loop. The executable ordinary
body expanded from 1240 to 2024 instructions, including
the epilogue and setup. Projection grew from 1360 to
2192. Each pair of paths in a kernel has 256 quantization
multiply-add instructions with opposite input register
parity. There is no stack allocation or local traffic in
either build. CUDA 12.8.93 inserted six C7519 fences
across the solver. The 13.4.92 build is free of these
diagnostics. Comparing the complete solver to 3f595331
gave 19 identical kernel bodies in 12.8.93 and 24 in
13.4.92. All 31 matched the second sandbox build with
12.8.93. Other hidden instantiations can have different
code generation even with unchanged control flow.

## Independent checks

A CPU replay compared the event stream per thread with
that of the parent. Both possible election states were
tested for all 384 threads over 2048 stages on both kinds
of product. The recorded operations include issuer
calls, waits, commits, group coordination, retirement
and the deferred releases. They match across 26764512
events, including 3145728 stage waits, 786240 gate
contributions and 131072 possible issues. Seven mutations
broke the comparison. The graph covered 10868736
projection vertices and 10452992 ordinary vertices and
caught all four cycles. The descriptor check covered
737280 pairs in the two paths and 98304 masks. The copy
model passed 64438272 requests with 15 fault controls.
The launch replay checked 811008 settings with ten fault
controls. These are models and do not establish device
execution speed.

The CPU reference tests covered 512 public outputs, eight
standard digests, six activation prefixes and three Rust
comparisons. The host suites passed eight units each.
Local builds used sm_90a and CUTLASS 3.9.2. No GPU or
driver on the GCC 13.3 host means no local score, peak
percentage, spread, clock, temperature, board power or
CPU utilization for this change.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

Staging used an external checkout and separate build directory.
