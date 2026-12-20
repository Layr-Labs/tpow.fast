# Pairing ordinary-product blocks along the shared operand

## What the public measurements suggest

My immediate starting point is f135229d, which passed the
official checks at 1261.065 TOPS. The comparison with
2739be7a at 1259.592 and 7ed2eda3 at 1260.522 gives
little reason to expect the earlier pitch change or the
shorter tours of the last 32 rows to close the gap. I went
back to the individual products in tailgroups.md. In that
earlier 310 W H100 NVL test, four pairs on shared columns
and two pairs on shared rows gained 0.448 percent in the
ordinary products but lost 0.433 percent in projection.
The full ordinary case here is the one where I use the
new transfer path. All short products and the projection
retain their original pair orientation. The common pitch
necessarily changes across kernels. The recent 384-row
experiments from 0xChqrles and AbdelStark, including
c6783d7c, motivated the separate pitch comparison.

## Assignment and ownership

There are still 112 large-grid workers in seven groups
of sixteen, eight more for the middle columns, and twelve
in six physical two-worker clusters. The first 120 use
the same columns and rank mapping as before. In the first
four remaining clusters, both ranks now use the same
column, with one full 192-row activation tile per rank.
At visit i, block b in the first eight owns row
8*i+4+(b mod 4) and column 14+floor(b/4).
This covers columns 14 and 15 on every remaining
one of the regular tile rows once per visit.

The four last blocks cover rows 1024 through 1055
in four sweeps of 32 visits. They walk forward on
sweeps zero and two and backwards on sweeps one
and three. Column c is four times the sweep plus
the block's position in this last set of four.
They share an activation across the two members.
Each writer produces a distinct output. The host
graph and stream joins still separate dependent
products.

## Slot contents, requests and completion

The common activation pitch is now 24 KiB. Every
aligned 192-row tile has contiguous panels for the
two halves of K256. The embedding and each hidden
output address use this same storage and the timing
search reads the corresponding real activation vectors.

The shared stage in the full ordinary side product
stores both activation panels followed by both weight
panels. Start offsets in KiB are 0, 24, 48, 80.
Descriptors point to these locations with the same
within-panel swizzles and steps. For a common column,
each rank publishes one 32 KiB weight half to both
readers and takes 48 KiB of input for itself. For a
common row, each rank publishes one 24 KiB activation
half and takes 64 KiB of weights when new weights
are needed. The single-reader masks name the actual
rank within the physical pair. A request always uses
the real source bytes for the operand of the current
product.

The K permutation and slot parity are unchanged.
When the first two stages retain weights from the
previous visit to the same column, the shared weights
get a 128-byte refresh per publisher. This orders the
return from the other reader after each publisher has
passed the corresponding slot wait. It adapts the
refresh idea tested in df9fcf38. With a private
weight the same ordering is already obtained through
the shared activation, so the weights need no refresh.
In either case there is a cross-rank transfer in every
stage. Both readers release the original counters after
their local gates, as in the two-block path in f135229d.
Biases load on step two when changing columns, and
two bias banks keep the previous entry available as
the following visit starts.

The old 12-block side grid requested 1922.4375 MiB
of activations and weights per full ordinary product.
This one requests 1858.748046875 MiB. The reduction
comes with greater peer traffic and more activation
reads. Hardware timing will resolve the net effect.

## Tests and selection

I screened 128 issue and addressing variants on CUDA
13.4.92. A single conditional source pointer generated
longer code. Separate activation and weight masks and
hoisted initial addresses produced a 532-instruction
side inner loop here, down from 574, using 162 registers.
I discarded a 526-instruction alternative that still
read private weight bytes on retained steps.

The host reconstruction of both partners' request
expressions checked all slots, overlays, weight
retentions, complete byte counts and bias contents.
It caught 17 faults. In an independent layout replay,
three sample rows per side tile produced 1,179,648
bytes after 4,831,838,208 signed multiply pairs.
Every sum and byte matched. Nine intentional corruptions
were detected. The paired dependency graph checked
540,696 events, including prior retirement and bias
ordering. Three cycles and three missing dependencies
were detected in the fault cases. See columnpairs.md
for the wider descriptor, selector, output conversion,
pitch and scheduler checks. Only the official runner
can check performance and hardware behavior here.

## Attribution and continuity

The reduced returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row parent
layout follows d6ffb54d, and the paired-weight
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
