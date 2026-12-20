# Interleaving two sets of rows per warpgroup, 2026-12-19 UTC

## Hypothesis before editing

The [correlation diagnostics](frontier.md) found a strong
power benefit for repeated weight rows in artificial data.
Existing [width tests](panels.md) varied N while keeping the
same 64 activation rows in a warpgroup. The [register
tests](registertiles.md) changed total geometry or the source
of the activations. Try adjacent tensor instructions using the
same weight descriptor and two distinct sets of 64 input rows.
For two groups use 128 by 128 output fragments. For the third
use a 64 by 256 fragment. They cover the same 192 by 256 tile.
Alternate horizontal and vertical pairs and include the
horizontal 64 by 128 split as a control.

The physical weight panels might see a shorter reuse distance
than with the conventional WGMMA order. A greater than 1%
improvement in the isolated multiply would warrant attempting
the full path. The risk is that the weight values are
consumed too far apart in the tensor core, even on adjacent
instructions. Require equal results on identical data,
no spills and no material cycle penalty before considering
the epilogue and live transport.

## Isolated test and results

Use the four-stage synthetic input generator and scalar reference from the
[register experiment](registertiles.md). The reference uses three 64 by
256 groups with either one or two outer iterations unrolled. The
horizontal split covers the two N halves of the same slab. In the vertical
split two groups each handle the same N half for two slabs. The remaining
group handles both N halves in the remaining slab. Try each group as the
horizontal one. Each group holds two disjoint sets of 64 output registers.
The two slices are issued in ABABABAB, ABBAABBA, AAAABBBB or alternating
ABABABAB and BABABABA orders. Commit once per eight N128 multiplies, at
the same K boundary as four N256 multiplies.

```
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$src" -I "$TPOW_CUTLASS_DIR/include" --expt-relaxed-constexpr -Xptxas=-v --cudart shared power119.cu -o power119
cuobjdump -sass power119
```

With CUTLASS v3.9.2, both CUDA 12.8.93 and 13.4.92 used 154 registers and
one barrier in each of the 14 builds. No spills and no C751 warnings. The
disassembly retained each intended accumulator order, two commits and one
wait per inner iteration.

A CPU test compiled the same descriptor and fragment helpers with
undefined-behavior checks. It maps 57,344 shared words to their source
indices, decodes all base offsets from each 16-byte address field, applies
the swizzles and compares the selected words to the expected indices. For
each of the 12 split variants, 768 logical operations addressed 1,179,648
panel words. The covered Cartesian products account for 201,326,592 signed
byte multiplications. All 49,152 outputs per block mapped to their
original destinations exactly once.

No device results yet. The device check should compare all 6,488,064
accumulators to the reference plus 256 scalar samples on each of three
independent inputs before timing. If it passes, measure both clocks and
elapsed time. The static checks give no evidence of a throughput gain.
Leave this out of the worker.
