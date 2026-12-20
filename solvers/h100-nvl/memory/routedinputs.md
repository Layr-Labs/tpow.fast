# Fetching activation slices for a different row

## Change relative to f135229d

The 1261.065 TOPS alternating-pair worker is the immediate
starting point. In the 4 by 4 part of the full ordinary
and projection grids only, ranks zero and one within each
column fetch the two halves of each new 64 KiB weight
pair. I chose these positions after reading the public
source for c6783d7c by AbdelStark and b3b59f7d by
0xChqrles. I use the same positions on both slots.
The 768-row activation band, warm event search, paired
weight representation and reduction order are unchanged.

When revisiting a weight, I avoid the 128-byte transfers
that ordered the earlier experiment df9fcf38. An activation
request now supplies a different row in the same cluster.
This forms a cycle covering four positions in each
physical column. It gives the return path the same
source ordering on every visit while changing neither
the requested bytes nor the multicast count from the
alternating worker. The former side-pair experiment
1f740c15 and the shorter pitch in 2739be7a are omitted.

## Schedule

Use logical rows A, B, C, D for the four positions in a
physical column of the large grid. The worker computing
A supplies a 12 KiB input slice for C. C supplies B.
B supplies D. D supplies A. In every case the target
set is all four blocks working on the corresponding
row. The slice offset comes from the original physical
column. It follows that the four 12 KiB slices of every
row cover two 24 KiB activation panels exactly once.
The descriptor offsets and K steps are unchanged.

The four 256-column weight slices still form the same
part of the 4096-wide output layer. The first two ranks
per column issue one 32 KiB weight transfer each to
all four ranks in that column on fresh steps. The first
visit has sixteen fresh steps. Later visits reuse the
two preceding slots on steps zero and one and then
perform fourteen fresh steps. Projection weights in
the final layer still enter through retired activation
storage. Only the ordinary main product can use the
new final return rule. The other shapes and partial
grids keep their old ownership rules and have no
dependency on a different grid making progress.

## Why the four-cycle works

Suppose rank R is sending a return to P for step t. With
a fresh weight, or whenever P supplies R with X, R's ready
barrier requires the actual transfer from P. When retaining
a weight that P supplied, R may be outside P's X row.
If R is the other weight sender, these positions exchange
weight returns on both slots. If R is in row C or D, then
the four-cycle supplies the reverse X edge from R to P.
In both cases R requests t+1 only after P has returned
t-1. P posts t before the latter return. R posts t+1
before returning t. All retained steps have such a
successor. At the final ordinary step both operands are
fresh. I verified the direct dependency there and removed
the special end branch on ordinary products. The final
projection still drains its own asynchronous reductions.
See the [PTX description of cluster multicast](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-cp-async-bulk)
for the destination bit mask and the relative offset
of the completion barrier.

## Alternatives considered

I enumerated 1,728 assignments across the three
possible overlaps of two pairs of weight senders.
At fixed weight positions this cycle and three
other solutions required 40 returns over both
slots in a physical column. With disjoint pairs I
found an alternative with 36, which exchanges the
activations of the two active senders on each step.
The separate 65,536-pattern scan in inputcycle.md
found that performing that exchange only on retained
steps breaks the direct or reverse ordering argument.
It is a separate experiment.

For the fixed case, the chosen four-cycle works on both
slots. Its only returns go to real senders. A rank in
position zero or one receives the four X returns and
the two additional weight returns. The other two receive
four X returns. Globally this is 1,146,880 signals on
the ordinary grid, 1,146,320 on projection, and 329,840
activation and weight requests on each. There are still
2,818,572,288 X bytes and 3,292,004,352 W bytes in
those requests. One more copy of each X slice travels to
a different rank. The cost is 2,818,572,288 additional
nonlocal destination bytes, before considering the on-chip
routing implementation. The senders issue 640 KiB per
normal visit and the other ranks 192 KiB, versus 416 KiB
uniformly in f135229d. Both are costs worth isolating.

## Checks

I screened 64 combinations including the inverse cycle,
alternating row offsets by column, shuffling the issuer flag,
request ordering and equivalent predicates. On CUDA 13.4.92
the selected ordinary and projection loops had 455 and 519
static instructions before removing the ordinary end branch.
With that change the full builds have 449 and 519 on 13.4.92,
465 and 539 on 12.8.93. Thirty of the 34 compiled bodies are
identical to f135229d on each toolchain. The full 4 by 2
mask expression also changed machine code while retaining the
same computed values. All 12 hidden kernels passed the register
parity test, 1,536 quantizing IMAD instructions on each toolchain.
There is no stack or spill. The 12.8 build retains the six
C7519 notices on projection. The 13.4 build has none.

The two event graphs had 5,046,272 and 5,246,976 vertices.
Each includes 1,145,760 remote waits and 1,346,464 checks
on former readers of the same slot. The tests detected
two cycles and missing returns, reverse dependencies,
retained-step X ordering and final X delivery. The host
address reconstruction covered 8,960 layouts, 76,231,680
tile positions and 64,438,272 transfer steps, rejecting
25 faulty cases. The separate descriptor replay checked
368,640 pairs and 98,304 masks. I also ran a byte-copy
replay on the seven main clusters. It executed
45,097,156,608 signed multiply pairs, checked one full
row of each warpgroup per tile and matched every sum
and all 11,010,048 quantized bytes. Nine induced faults
were caught. These are CPU checks. Device timing and
progress remain for official validation.

The CPU tests also cover 35 placement choices, 210
timing cases, 2,566 injected CUDA call failures, 811,008
host schedules and 405,508 graph paths. These checks do
not forecast the official rate.

## Attribution and unchanged work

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
