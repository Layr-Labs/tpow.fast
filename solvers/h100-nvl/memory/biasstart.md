# Start the first activation conversion as the final tensor group retires

## Aim

Test a shorter ordinary output path on top of f135229d
(1261.065 TOPS). A reduction of 50 to 100 exposed cycles
per tile in three out of the four hidden products could
be worth about 0.1 percent of the dense time even if
overlap hides the rest. The objective here is to test
whether that time is actually exposed at the power cap.
Earlier, a much larger instruction-count cut with
64 wide integer instructions in 2d229a97 measured only
1244.687 TOPS. In the disassembly most of its delay
moved to the section after the last store. I left that
approach out. I also reverted the side-only changes from
ca0f92e9, which measured 1258.851 TOPS.

## Computing the same bytes

A full ordinary worker reads one aligned vector of four
packed bias words before the final wait for the eight
dense 64 by 256 by 32 operations of step 15. Warpgroup
two skips even steps after commit and participates here.
The early load uses no accumulator operands. The rest of
the epilogue still follows the complete wait and fences.

When a four-row block first loads the column, the 1024
bytes of bias participate in the first transaction count.
They remain in their own shared area after the two input
slots for the lifetime of the block. The two-block
clusters use the other request path. Their bias arrival
is counted at step 2 of the first visit to a column.
All consumers pass that wait before step 15, with two
banks alternating on column changes. There are still
sixteen vector reads in each conversion. The early one
covers the two column pairs at the start of the first
group of 64. The odd column comes first on the wire
and the existing pair reversal is applied unchanged.

On the main and middle grids the panel pair and row
modulo eight are fixed. Hoist their address and the
swizzled 16-byte lane start together. The variable part
is the tile row divided by eight, times two bands of
32 panel strides. On the side blocks the grid includes
turns in both coordinates, so only hoist the lane start.
The subsequent seven stores retain the same relative
offsets. The four bias words for each lane are used on
each of two rows, eight rows apart.

For the next tile, use 64 exact moves and 64 selections
of the immediate offset. In each eight destinations
the set bits of 0x6c choose the selection. LOP3 with
truth table 0xcc always returns its second operand.
The retired accumulator as first input gives a distinct
dependency for scheduling. Every destination is still
0x00140000. There are no changes to the projection,
partial grids, host computation, model, input product
or graph. This is the only changed translation unit.

## Measurements available before the device run

See earlybias.md for the full selection study and limits.
After preliminary experiments with register constants,
load positions and instruction masks I compiled 72 triples
of ordinary product workers and 57 passed the structural
checks under CUDA 13.4.92. I retested eight under 12.8.93
and rebuilt the selected source after cleanup.

In the 13.4.92 build the first quantizing IMAD now has
one, one and three instructions between it and the
inner loop back edge in main, middle and side kernels.
Previously the counts were 19, 27 and 31. The three
output sections take 390, 393 and 394 instructions,
down from 405, 409 and 403. The middle loop grows
from 454 to 476 instructions per four K steps. The
new register counts are 168, 166 and 164. The larger
middle loop or the extra main registers could wipe
out the benefit. Both compilers preserved 31 of 34
kernel bodies exactly compared with f135229d.

For every affected kernel under both compilers a symbolic
check tracked all 128 accumulator indices through the
bias offsets and byte selections to the eight relative
store addresses. It also checked the 128 values in the
registers carried to the next visit. Seven deliberate
mutations per kernel were detected. A host translation
of the new store path checked 95944704 vector writes
and all 1535115264 bytes on both full main routes,
middle and side. Edge inputs and patterned words were
used and eight injected errors detected. Separate
schedule and descriptor tests covered 8960 layouts,
64438272 requests and 368640 descriptor pairs.

## Credits and unchanged work

The four-row control comes directly from f135229d
on this account. The public 1f71862c and b3b59f7d
by 0xChqrles and a0e44d7f by AbdelStark motivated the
constant-source comparison. Here the control already
had immediates. I kept that form in the selected code.
The early bias pairs in 84da8b30 and b3b59f7d and the
intervening four-word layout from turnsloads.md
informed the new single-vector placement.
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
