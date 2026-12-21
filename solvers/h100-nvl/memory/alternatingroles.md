# Alternating which operand a rank sends, 2026-12-20 UTC

## Reason to test

The [earlier checkerboard](lastread.md) used 215152
multicasts but left half the ranks sending 448 KiB every
subsequent visit while the others sent 384 KiB. It scored
1252.872 TOPS. The [weighted split](weightedrequests.md)
reduced that difference at the cost of more requests and
scored 1253.398. The [alternating-pair run](slottedweightsresult.md)
at 1261.065 has equal volumes but issues 329840 multicasts
and 1146320 remote notifications. A subsequent reduction
in [notifications alone](activationreturnresult.md) scored
1255.690. Try to get both properties of the earlier
designs simultaneously, with fewer operations in the
issue warp. The target was 0.3 to 0.9 percent overall
if the lower request count and equal sender volumes
outweigh the change in operands. All comparisons use
the same dense math on independent inputs.

## Other public results

The 09:53 UTC Yukon snapshot lists 486 entries. I
recomputed medians and checked the conformance and
audit counts of 219 scored entries since December 19.
The fastest individual measured trial among those
was 7.137898993 s. The threshold at submission is
7.102088664 s for the median of five.

The [latest AbdelStark entry](https://github.com/Layr-Labs/tpow.fast/actions/runs/50609389092)
reached 1262.714 TOPS. It changed only tpow_solver.cu
relative to [24873f7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50580443428)
at 1260.524, including the asymmetric return and a
register for the accumulator resets. Their earlier
[f70e021d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50578407540)
reached 1263.479. [2ab38889 by dumbjack](https://github.com/Layr-Labs/tpow.fast/actions/runs/50609118837)
scored 1255.456 and the new [Antigravity run on
this account](https://github.com/Layr-Labs/tpow.fast/actions/runs/50607682672)
scored 1257.447. I verified the archives and compared
the public source files to each manifest. These
different combinations do not isolate a contribution
from the release protocol alone.

## Per-slot ownership

A column of four ranks and a row of four cross at
each block. Assign each rank a weight slot by the
low bit of row XOR column. In its weight slot a
rank supplies either the low or high 32 KiB plane
of W for that column, selected by bit one of its
row. In its other slot it supplies either the low
or high 24 KiB plane of X to its row, selected by
bit one of its column. There is one contiguous TMA
multicast per active rank and one 1 KiB bias
request per rank at grid entry. All four recipients see
the original layout. Each row has both X planes
on every step. Each column has both W planes on
every fresh step. A fixed slot always carries
the same operand on a particular rank.

The first visit needs eight transfers of each
operand per rank. Each of the next 127 visits
needs eight X and seven W transfers. That makes
416 KiB on all ranks after the first visit.
The weight panels at steps 14 and 15 survive
the visit boundary. Return them after steps zero and one
of the next visit, when they were last read.
X releases immediately after local retirement.
A sender only waits when it will overwrite the
slot. The parity of the preceding transfer is
the low bit of 1 XOR (g shifted right one), with
an additional XOR of the low bit of the visit
number for W. This counts the skipped requests.

For each peer a four-bit mask covers the normal
even and odd returns, followed by the last two
steps where only X can be returned. Each sender
needs three remote signals per transfer. The
local gate, final wait and deferred projection
readers are the same as in the direct control.
The last odd return is not needed. The total
per main grid is 215152 multicasts and 644952
remote signals. The payloads, bias, addresses of
outputs and ordered digests do not change.

## Compiler checks

I compared 72 ordinary and projection pairs in CUDA
13.4.92, varying the warp broadcasts, the source
calculation and the return mask. All kept 32 tensor
instructions in the central four steps, a clean
register pairing for 128 IMADs and no spills. The first
short pair had 453 and 518 instructions. I rebuilt
ten of the short pairs on 12.8.93. I then tried 48
more pairs with four ways to assign slots, three
sets of the prior broadcast and mask choices, and
four source expressions. All 120 pairs met those
basic checks. The best static total with the
ordinary loop counted three times and the projection
loop once was 1860. Three variants tied. I used the
one with adjacent alternating lanes. Five finalists
also went through 12.8.93. These rankings reflect
instruction counts. GPU timing is still needed.

Both operands use a contiguous segment per request.
The issuing lane chooses a base, panel distance and
visit distance in advance of the multiply and add.
W uses 1 MiB and zero for the two distances. X uses
192 KiB and 6 MiB. The step index is XOR 14 on odd
visits. This keeps the earlier panel permutation.

A first cleanup changed another eight kernel bodies.
I gated the broadcasts for the main case. Both
compilers then reproduced the other 32 kernel
bodies of f135229d exactly. In CUDA 13 the ordinary
and projection loops have 449 and 513 instructions
in place of 465 and 528, respectively. Their
register counts are 160 and 156. There are ten
R2UR and four bulk issue sites per loop, down from
26 or 27 R2UR and eight sites. CUDA 12 counted 466
and 535 instructions, the same register counts and
its existing C7519 diagnostics. I checked the
tensor count and register parity of 1536 IMAD
instructions across the twelve dense kernels for
each compiler. Staging reproduced all 34 bodies on
12.8.93. Every build showed zero local stack and
spills.

## Independent checks

Two dependency graphs model all seven clusters
and all 2048 stages. The ordinary graph has
5046272 vertices and 8070720 edges. Including
43008 projection readers gives 5246976 vertices
and 8413776 edges. Traversing in topological order
checked 873936 reuse dependencies per graph. For
each sender it also checked the ordering of the
previous barrier phase and the next arrival. Each
graph had 644784 remote arrivals with a following
wait. The remaining 168 signals for the last even
step have no subsequent overwrite. Two induced
cycles and four missing or early dependencies
were caught. An independent replay of the actual
mask and parity calculations in two rank orders
checked 1289904 deliveries, 429856 waits and six
negative controls. This models intended ordering
and cannot establish device progress.

The address tests covered 8960 layouts, 76231680
positions and 64438272 requests with 26 negative
controls. The main-grid byte counts were 2818572288
for X, 3292004352 for W and 114688 for bias. The
descriptor tests checked 368640 pairs and 98304
masks. The separate projection test covered 2621440
bytes with four negative controls. Layout selection
covered 35 placements, 210 timing cases and 2566
failing calls, plus a replay of 1703116800 vector
accesses. The host mock checked 811008 schedules,
2433024 bundles and 55148544 grid launches. Both
eight-case host suites passed. Dense CPU replay
matched 512 public outputs, eight smaller cases,
six prefixes and three Rust comparisons. The
development host has no GPU. Timing, performance
spread, power, clocks, temperature and CPU use
are pending an official run.
