# Column-dependent assignment of 64-row projection slices

## Scope and expectation

I changed two kernels in the worker from f135229d,
which scored 1261.065 TOPS. Each row of blocks has
16 columns. All 16 contribute to the same partial
sums in the projection. Each physical warpgroup of
128 threads accumulates 64 rows, so the first group
of each block in a row reduces the same 8 KiB. The
second and third groups have their own common 8 KiB
destinations. It is possible for the same issue warp
in different blocks to reach the reduction at similar
times, especially within one cluster.

I tested a different ownership function that should
help in that case. I expect at most a small change,
about 0.5 to 2 percent of the projection product or
0.12 to 0.5 percent on the job if enough requests
overlap. The same bytes must still be written, and
different groups meeting in time could take away the
benefit. None of the issue times is assumed in the
correctness argument.

## Selecting a rotation

For each of 16 columns choose one of three cyclic
permutations of the groups. For each physical group
count unordered pairs of columns that update the
same destination. In the parent that is 120 pairs.
With three destinations the minimum is 35, from
6, 5 and 5 columns. An aligned group of four must
still have at least one pair. I require that minimum
for every group of four in both activation bands.
The second band includes two columns with the old
side kernel. Enumerating all remaining 36 cubed
times 10 choices gave 124416 of 466560 assignments
meeting the row minimum on both bands.

I broke ties by counting pairs in shorter sliding
windows and corresponding positions across groups
of four. The lowest lexicographic assignment among
the winners gives the rotation (column + 1) modulo
three. The 16 fields of two bits fit into 0x49249249.
A compile-time test of all 48 combinations ensures
the table and the arithmetic agree. See the included
projectedslices.md for the placement criteria and
the CPU checks.

## Maintaining the data and storage lifetimes

Only the full four-row projection grids change.
Each block has a fixed column across visits. Read
it from the existing linear index and compute a
row piece before entering the visit loop. An input
descriptor starts at the selected piece in units of
512 sixteen-byte vectors. Use that offset throughout
the 4096 terms, on both X panels of every stage.
The bias and both weight sources still depend only
on the column. Conversions, tensor instructions and
the number and order of all terms are unchanged.

In the last odd stage the first four instructions
use the high X panel and the following four use
the low one. Warpgroup two waits until only the last
group may be outstanding and executes its local
barrier. It can reuse its own high 8 KiB piece for
the 32 by 256 weights. Other groups can still be
using their own inputs, so all four copy iterations
and all three descriptor calculations must select
the piece belonging to physical group two. The issue
and wait sequence for this copy is retained.

The local slab holding the sums still uses the
physical warp number. After the async proxy fence
and group barrier the same elected lane reduces
the same consecutive four 2 KiB slices. The global
address follows the logical piece in units of 2048
words. Each of the 16 column terms reaches its own
rows exactly once. Unsigned 32-bit addition is
associative and commutative. Deferred source waits
and the final drain remain in place. The side grid,
short work, input product, first three hidden
products and final ordered output follow the parent.

## Cross-checks before ranking

I tried 96 isolated compilations of the 4 by 4
projection and 28 of the 4 by 2 projection. After
excluding spills and compiler issues I chose the
shortest main loop among the candidates for the
selected rotation with a short middle loop. On
CUDA 13.4.92, main and middle have 529 and 522
instructions in the repeated region and use 161
and 158 registers. There are 32 wide integer tensor
instructions in each repeated region. The parent
has 528 and 519 instructions. All 32 other kernel
bodies are identical on each of the two compilers.

The shuffled replay checked 207618048 contributions
on 1122 regular and portable schedules against an
independent reference. The descriptor check covered
283115520 pairs, and the projection weight test
checked 7864320 bytes in all three possible
locations. Eight broken reduction controls and four
broken weight controls failed. I rechecked the full
112-block dependency graphs for ordinary and projection
grids, including 1217664 reuse checks on each, and
replayed the host launch arithmetic for 811008
schedules. These checks cover ordering as modeled.
On-device scheduling and performance remain untested
until the official benchmark.

## Credits and unchanged work

This is a derivative of f135229d on this account.
I retained the alternating weight pair requests and
the real-activation placement test. The reduced
returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The preceding split experiments were ca4edc28 and
0be6f714. In a full main cluster each rank sends 12 KiB of X.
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
