# Preserving both accumulator starts with one wide integer operation

## Question

The reference f135229d used two pairs of weight senders
on alternate slots and scored 1261.065 TOPS. A subsequent
simplification using fixed suppliers in df9fcf38 scored
1254.882. I return to the rotating schedule and test a
different cost. In every complete hidden product a thread
needs 128 fresh 32-bit accumulator values at the boundary
between visits. Can we issue two assignments together,
keeping exactly the original values and the original bias?

Three public results inform this experiment. akki-rock05
used paired starts with variable values in cb804ae5. My
earlier widewords.md also needed different starting values
across output channels to stop the compiler from collapsing
the products. The floating-point resets described by ercw
in 486c882d motivated pairreset.md and the use of a zero
coordinate. The work with a common register by 0xChqrles
in 1f71862c prompted a closer look at how the compiler
encodes the repeated constant. Here the ordinary parent
uses immediate moves and one logical assignment for every
four words in each lane.

## Integer assignment

All the hidden block launches use one dimension with
384 threads. Consequently the y coordinate is zero for
every thread. In the repeated epilogue for a complete
grid, take even indices i from 0 to 126. Use an unsigned
32 by 32 bit product of that coordinate and i plus three.
Keep all 64 bits. Then add 0x0014000000140000. Store the
low word in i and the high word in i plus one. The distinct
odd factors range from 3 to 129. They give each instruction
a separate expression while the zero operand guarantees
the value of every product.

Each resulting word is exactly 1310720. For a signed
4096-term dot the worst endpoints including that offset
are -65273856 and 68419584. Both are well within the signed
32-bit range at every prefix. Keep the same signed saturating
matrix instruction, bias subtraction, scaled multiply-add
and byte extraction. Initialization of the first tile is
unchanged. There is no change in quantization arithmetic.

For the ordinary product the two results are assigned
after the last use of the corresponding accumulator pair.
In projection assign the same pairs while the bulk reduction
reads its slab. Keep all existing protection of those
concurrent reads. No reset in a short grid is changed.
The launch checks include ordinary, projection, graph
capture, direct and alternate cluster cases.

## What the compiler emitted

In the first trials the explicit mad.wide form emitted a
wide multiply followed by two extra adds. That is more
expensive in static instructions than the original two
assignments. I reduced the expression to a standalone
compiler test. A volatile unsigned wide multiply, then an
ordinary unsigned 64-bit addition in C++, can produce one
IMAD.WIDE.U32 with a register pair as addend. A separate
test with only C++ expressions sometimes chained the
products so that one pair became the next addend. I kept
the independent multiplications and one common seed pair.
The full comparison is in integerpairs.md.

I tried 68 ordinary loop variants, then 32 paired ordinary
and projection builds, and eight further tests of the middle
group. These included varying the source registers, factors,
instruction spelling, initial assignment and statement
order. I excluded builds with spills. The final change is
limited to the full 4 by 4, 4 by 2 and 1 by 2 groups in
both ordinary and projection roles. The other 28 device
functions match the parent byte for byte within each
toolkit.

The main path in CUDA 13.4.92 has 1208 instruction slots
in the ordinary product and 1384 with projection. Both
shrank by 64 slots. They use 157 and 160 registers.
In both the 12.8.93 and 13.4.92 builds, five kernels
write all 64 pairs to the final register range directly.
The ordinary 4 by 2 variant writes 60 pairs directly.
I traced its eight remaining word moves to the correct
final locations. Each wide instruction uses the zero
coordinate and both original starting words, including
the final write which can reuse a source register.
There are still 128 opposite-parity source pairs in the
quantization multiply-adds of each kernel. Shorter static
code leaves the cost of the wide integer pipe, bank use,
clock and issue overlap open to measurement.

## Validation

The disassembly test compared the immediate factors,
two-word destinations, source values and last writes.
It caught five mutations per changed kernel on each build.
The host arithmetic test checked 12976128 starting words
and caught eight corruptions. An instrumented CPU driver
for the compiled host code checked the launch dimensions
through six scenarios in each toolkit. I also repeated
the unmodified schedule and event replays, including
76231680 positions, 64438272 requests, 1217664 reuse
checks for each product type and 811008 host schedules.
The CPU tests cannot measure actual GPU progress.

## Credits and unchanged work

The sender study in f135229d followed the two-supplier result
b3b59f7d of 0xChqrles. Its rotating version is unchanged.
The earlier two-row integration and model search were in
6afb50d7 and 78c996c2. The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The preceding split experiments were ca4edc28 and
0be6f714. Here every rank has a 12 KiB X transfer.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The inherited selector adapts the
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
