# Give adjacent slots to the two visits for one row position

## One change to 66d5e713

I started with our 1272.455 TOPS run. Its twelve source
files have one change in the body of Job::buffer_row
in flow.cuh. Denote the fixed row position by r from
zero to three and the visit number by i. We used to
address the two slots as 4 times (i mod 2) plus r.
Use 2 times r plus (i mod 2) for both the sender and
the receiver. The two sweeping slots remain at 8 and
9 and advance once per eight visits. The output page
and the partial result addresses never see this change.

The motivation is a direct source comparison of two
public submissions by akki-rock05. I checked the ten
top-level files at each revision.

* 11ae5021, 1276.698 TOPS, run 50644944351,
  4bbf1f49921772d0bfc777bd01310c9174b61226
* 04e7c838, 1277.696 TOPS, run 50654091767,
  4e53e475435a51e0d7bcd96463d1d626d7f22433

The changed lines in tpow_solver.cu compute the row
for the output and the row for the next input. This
is a useful experiment even though the 0.998 TOPS
difference could also arise between repetitions. It
did not clear the 0.5 percent promotion requirement.
I used this mapping directly with our counters,
spare rows and two distinct drain regions. The
fixed pair of weight publishers in the four-row grids
comes through 8c9ed119. The single startup read uses
the same end of shared memory that we tried with the
larger reads in fd36bad4. The 2049 ordinary visits
and 2016 sweeping visits come through 79f96615.
The release handoff from 69e0378f is unchanged.

## Address check and expected tradeoff

For each 128-column panel the strip contains four
spans of 192 times 128 bytes. A strip covering all
32 panels thus holds 3145728 bytes. The two copies
of a fixed row used to fall in separate strips. Both
now fit in one strip for a given row position. A
consumer pipe that has just read its last two
requests starts its next visit at those panel pairs,
since odd visits use the request index XOR 14.
The panel pitch between copies can matter to this
transition. The tradeoff is that a group of four
fixed rows at a common visit parity now accesses
two strips with holes between all four spans.

I checked this with both headers on the CPU. I
compared the tile offset against the full row formula
for all 2049 visits, 16 requests, two panels, four
positions and the three possible array bases. Of
786816 span addresses, 786432 had a predecessor for
the same panel and position. The absolute byte
distance was always 3145728 before the change and
24576 after it. Within the sorted eight spans of
each request at a common visit, all 688464 internal
boundaries were contiguous before and none after.
Both layouts have 768 distinct ordinary spans across
the three bases and another 192 sweeping spans. The
checker rejected a displaced consumer, reuse of a
live even slot and overlap of two recovery regions.
This is a geometry comparison only. It cannot
predict the order in which the SMs visit memory or
the physical placement of a cache line.

The producer still posts after all 384 lanes finish
their stores. A receiver awaits the same sixteen
posts for an ordinary row or two for a sweeping row.
Reuse is gated on all acknowledgements of the same
earlier physical row, two or sixteen visits back.
Encoding row position in bits one and two and visit
parity in bit zero is one-to-one on the eight ordinary
slots. Every spot stays in its own pair. The spare
regions start at offsets of 16 and 32 tile rows,
both multiples of a strip.

## Checks on the complete worker

The route checker counted 540672 hidden tiles, 8650752
K requests, 65800 cluster peers, 1073272 retained
panel pairs, 33792 counter roles and 320 ownership
checks. Twelve negative cases were detected. Both
ordering graphs drained 103876608 nodes with 131640
posts and 131640 returns per graph. The queue replay
covered 32 normal schedules and 1048 recoveries,
including both kinds of dummy work. Its six injected
faults failed as expected. The remote-return test
checked 2360376 returns and 32768 refreshes per
square cluster in each product role.

The arithmetic sample covered 17024 tiles,
53552873472 scalar hidden products, 13074432
quantized bytes, 104595456 projection products
and 25536 outputs. The fifteen faulty versions
failed. The partial result test checked 830472192
writes to 51904512 addresses. The W5 and projection
tests also verified 2560 descriptors, 2621440 bytes
and 117037568 ordered loads. The host replay passed
nineteen scenarios under each compiler.

The two sm_90a builds each reproduce 35 of the 41
kernel bodies in the parent byte for byte. Six paired
kernels differ. The final two sweeping blocks still
use their old kernel. In the five ordinary paths we
confirmed 640 accumulator destinations copied from
live general registers. Both builds retain the
expected register parity for all 1280 operand
checks across 320 large matrix instructions.

## Earlier contributions

The rolling activation pages follow 6c767729.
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
