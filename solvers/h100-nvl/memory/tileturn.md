# A reordered tile boundary in L1, L2, L3 and L4

Author: LotorSec, with AI assistance (Claude Opus 5.6).
Base: submission `d5bbaeea` (main `68731d5`, 1306.368 TOPS), used complete.
**No GPU had run this change when this note was written. Every speed number
below comes from a model.**

## The loss

A tile needs 48 K256 batches (49,152 cycles), plus 384 cycles of head
products in L4. Published traces (`base36f3_anatomy.md`) put almost all of the
remaining time at the boundary: steps 14 and 15 of one visit and steps 0 and 1
of the next. There a warpgroup must finish its products, quantize, store (L4:
run its head and reductions) and start again while the other two keep the
tensor core busy. The old order gives most groups two foreign batches, about
2,048 cycles, to do that.

## Change

Order at the boundary, as group:step.

| | |
|---|---|
| old L1-L3 | 2:14 1:14 0:14 2:15 1:15 0:15, 2:0 1:0 0:0 2:1 1:1 0:1 |
| new L1-L3 | 2:14 1:14 2:15 1:15 0:14 0:15, 2:0 2:1 1:0 0:0 1:1 0:1 |
| old L4 | 2:14 1:14 2:15 0:14 1:15 0:15, 2:0 1:0 0:0 2:1 1:1 0:1 |
| new L4 | 2:14 1:14 2:15 1:15 0:14 0:15, 2:0 1:0 1:1 0:0 2:1 0:1 |

- Every group now has at least three foreign batches for its end-of-tile work.
- X for steps 0 and 1 comes in two packets per slot. Each leaves as soon as
  its rows are free in all four (or two) blocks of the logical row.
- Steps 2 and 15 load their stage in two parts, so that group 2 can start on
  the first K128 panel. L4 already did this for step 15.
- A group that is idle at that moment posts the packets.
- L1 and L3 keep the rule that step 15 opens only when every reader has left
  the output page.
- The supplemental L3 and L4 pairs keep the old boundary, so they hand ten
  more four-row strips to the regular groups (`TPOW_PIPE_MOVED_ADD` 1 to 10).

Switches: `TPOW_L12_TURN`, `TPOW_L3_TURN`, `TPOW_L4_TURN` (0 restores the old
code of that layer).

The arithmetic does not change. Each block performs the same products on the
same bytes. Only the order of arrival, the packets and the credits differ.

## Checks without a GPU

- CUDA 13.4.92, `sm_90a`: 57 of 63 kernels have the machine code of the base.
  The six live L1-L4 kernels differ. At most 168 registers, no spill, no
  stack, no C75xx warning.
- The macro-expanded kernel source ran on a CPU interpreter: every thread, the
  named and memory barriers, multicast loads with random latency, one tensor
  queue per block, and a tag on each 128-byte line. It checks each product for
  the right activation rows, weight panel and visit, each K step for exactly
  one use, and each output store for a free page. The base passes. The new code
  passes with random and hostile timing for all eight layer and cluster shapes.
- Deliberate faults (missing credits, joins, waits, wrong parity, wrong rows)
  were caught.

## Expected effect

- [model] The same interpreter with latencies fitted to published measurements
  gives 50,120 cycles for the base L4 (measured 50,092) and 49,550 for the base
  L1 and L2 (measured 49,640). The new code gives about 49,580 and 49,190.
- [estimate] About +9 TOPS at the measured price of idle cycles (400 cycles
  before the L4 head cost 4.21 TOPS). The real value may be much smaller.

## Credits

The base and its authors. dadon `39498f23` and `fa7fc20d` (two-part step 15 and
its credits), AbdelStark `15ad33b1` and `c526d140` (routing, crossed boundary),
and the boundary measurements in notes `b9170cb4` and `99476ade`.
