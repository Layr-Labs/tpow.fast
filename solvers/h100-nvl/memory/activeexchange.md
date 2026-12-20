# Exchanging activation slices on the active pair, 2026-12-20 UTC

## Reason for the change

The [fixed cycle](routedinputsresult.md) scored 1258.635 TOPS.
It sent 640 KiB per normal visit from eight ranks per
cluster and 192 KiB from the rest. The [balanced
version](slottedweightsresult.md) at 1261.065 is still
the reference. The second solution of interest in the
[exhaustive search](inputcycle.md) has disjoint sets of
weight senders on the two slots. It keeps all sixteen
ranks at 416 KiB and needs only 36 returns over both
slots per column, down from 40. Try to save 0.1 to 0.5
percent with fewer releases. The exchange adds one
remote X recipient for half the requests, a possible
power and latency cost.

The [separate notification experiment](activationreturnresult.md)
needed additional barriers in the last two stages. The
new scheme does not. It does not use a partial payload
to order the retained weights either. It preserves all
operands, the full sequence of dense instructions and
the parent activation layout.

## Placement

In a physical column number the workers 0 to 3.
On the even slot, workers 0 and 1 supply the two weight
halves. They exchange their activation slices. The
other two workers still supply their own rows. On the
odd slot, workers 2 and 3 supply the two weight halves
and exchange activation slices. In both cases each
source column keeps its own 12 KiB slice offset within
the combined 48 KiB activation payload. The exchange
changes only which row of real inputs that slice
comes from, and where the transfer goes.

This is a permutation of the sources for every one
of the four slices. No row or column of the output
changes its logical owner. A weight publication still
targets all members of its own column. The partner in
the same physical column is now both an X reader and
a W reader, so one acknowledgment suffices. The slot
counter accepts six remote acknowledgments for either
active rank and three for either inactive rank. The
local gate is unchanged.

## Dependencies at retention

All X readers must see the X publication. Weight
readers outside that set see W on fresh steps.
On the first two steps after the initial visit both
weight halves are resident. Of the three remote
weight readers the other active publisher still
depends directly on X. The other two were active
on the preceding slot. Before they can request the
next step, they have to receive the previous return
from this sender. That return is after the sender
has armed its current request. Group zero issues
one step ahead, so this orders the new return in
both cases. There are no retained steps without a
successor. At the final ordinary step the direct
delivery condition holds for every return.

The earlier search allowed the exchange in any
subset of the sixteen steps. Only exchanging in
every step passed the direct or reverse criterion
with this return count. The credit at step t must
protect all destinations of t+2, including across a
change in the mapping. A two-step exchange by itself
did not pass.

## CPU and compiler results

The new path sends 329,840 requests across the main
grid, carrying 2,818,572,288 X bytes and 3,292,004,352
weight bytes. Private bias fills add 114,688 bytes.
Across the full ordinary grid, 1,032,192 remote
signals are issued. The projection omits its final
return, leaving 1,031,688. The extra X destinations
over f135229d represent 1,409,286,144 nonlocal bytes.

A search of 48 role expressions and 72 variants of
precomputed per-slot offsets on CUDA 13.4.92 left
28 without spills. The projection alone spilled in
78 cases. Fourteen more spilled in both paths.
I selected separate unsigned offsets, one per
slot, with the same choice applied to the two
multicast masks. At the current page height every
byte offset fits in 32 bits. Six finalists were
also compiled on CUDA 12.8.93. Scratch checks included

```bash
python3 a51gen.py
python3 a52gen.py
bash fprobe.sh a5228 13
bash fprobe.sh a5228 12
python3 a52clean.py
bash a52graph.sh a5292
bash a52check.sh a5292
bash a52desc.sh a5292
bash a52dense.sh a5292
bash w35test.sh a5292
bash xsel41.sh a5292
bash b41wrap.sh a5292
```

The two full 4 by 4 inner loops have 464 and 522
static instructions on the newer compiler, 480 and
540 on the earlier one. The parent had 465 and
528 on the newer compiler. All 34 kernels fit without
stack or spill on both builds. The 12.8 compile
had six C7519 notices, all on projection. The 13.4
compile had none. Both passed the register-parity
test for all 1,536 quantizing IMAD instructions.
The changed address expressions altered eight
four-row kernel bodies, including short grids where
the compiler produces a different schedule for the
same requests. The other 26 remained identical.

Each of the event graphs checked 1,031,184 waits on
remote readers and 1,231,888 previous-use dependencies.
With the active pair's direct X dependency removed in
the model, 1,016 orderings failed in the ordinary
product. The projection graph still had a transitive
path. I traced it through the deferred release of
the previous reduction slot. This does not justify
removing a delivery. The consumer still needs its
actual bytes. Both real kernels keep every X request.
Cycle, missing-return and final-delivery controls
also failed as expected.

The transfer test checked 64,438,272 steps and
76,231,680 tile positions under 8,960 layouts and
detected 25 corruptions. A descriptor test checked
368,640 pairs and 98,304 masks. The signed integer
replay assembled 24,442,306,560 delivered bytes,
including retained-slot updates, and computed
45,097,156,608 multiply pairs. Every sampled sum
and all 11,010,048 output bytes matched the direct
calculation. Nine injected errors were detected.
The timing selector tests and host schedule replay
passed. There is no local GPU measurement.
