# A parallel search over 4,096 output rows, 2026-12-19 UTC

The public write-up for f602b4a3 by 0xChqrles reported
a further improvement in switching costs from pricing
individual rows and packing cycles in parallel across a
whole layer. Test a new implementation on top of
[u775](sparepage.md). The objective and pilot data are
from [the directed order study](directedrows.md). In that
work a larger pool of 4,096 labels reduced the weighted
distance more than trying more continuations in a pool
of 2,048. Try to bring the directed distance below 16,150
with at most 12 proposal rounds. Also check the price of
the remaining cleanup. A 0.25 W change would be marginal
if it took several extra milliseconds to construct.

## p907

Compute all 4,096 by 4,096 distances for each square weight
matrix, in 64 by 64 lower triangular tiles. Each distance
comes from the two population counts minus twice the
population of the bitwise intersection, followed by the
same clipping as o554. A scratch page holds the 64 MiB
raw inputs, 64 KiB of biases, 64 MiB of distances,
32 KiB of population counts and four 204,944-byte groups
of temporary arrays. One group belongs to each matrix.

During each of eleven rounds, take each remaining row as
a possible center. Keep its three nearest rows in distinct
16-label buckets, excluding its own bucket. Assign a
temporary price equal to the integer mean of the shortest
two distances. For each of three paths through the center
try closing the cycle with a free row from another bucket.
The objective is to minimize the four edges minus the
four vertex prices. This favors using difficult points
before they lose their few good neighbors. The other
rows' prices are constant during a round.

1. For a closing point d, add to its two incident edges
   the quantity 255 minus its price. A 16-bit minimum key
   holds that sum in the high bits and d modulo 16 in the
   low four bits. Its maximum is 12,255. Occupied points
   get a base penalty of 16,384. No addition within a
   16-bit lane reaches 32,768. Use Hopper packed
   add-and-minimum instructions for pairs of points.
2. Submit only the best cycle per center. Four atomic
   minima name the requested owner of the four labels
   using a total order by score and center index.
   Accept a cycle only if it wins all four. Thus no
   accepted cycles overlap. A block scan publishes each
   one to a distinct position in center order. The
   occupied flags remain unchanged during proposals.
3. At the end 4,096 minus four times the acceptance count
   is a multiple of four. Form cycles from the remaining
   pool without any bucket restrictions. Each choice
   removes one row. This works even if every distance is
   equal or the greedy phase accepted no cycles.
4. There are 32 chains of length 32 per layer. Start one
   at each of the first 32 cycles. Each chain asks every
   warp for its best free continuation in all eight
   orientations. Use the same price and directed closure
   calculation as o554. Process chains with cheaper first
   choices first. Equal priorities rotate by eleven chain
   indices per position. A lane can offer the first free
   cycle in its pool if another chain already took its
   best. Fallback keys are larger than every real offer.
   There are enough cycles for all chains at every step.
   Remove every selected cycle from the free set.

The rows are relabeled only once. The existing repacker
applies the inverse effect to the next layer's columns,
including the final projection. u775's seed-dependent
weights and output equations are unchanged.

Run the full selection and packing on the side stream
after the raw model event. Capture and upload the
permutation graph during initialization for repeated use.
Every replay receives freshly computed inputs and clears
all of its bookkeeping. Keep the direct launch fallback.
The embedding on the first bundle runs on at most 42
pairs of SMs to leave room for setup, as suggested in
f602b4a3. Later bundles have the full embedding grid.
The first hidden layer waits for the packed model event.

## Measurements on the CPU

Eight development and 32 other 4,096 by 4,096 matrices.
The six distance columns after the case name use true bit counts,
measured on the same 32 evaluation matrices for all
methods. The directed weights are those of the previous
study. These are row-level statistics.

| Method | H01 | H12 | H23 | H30 | Same | Next | Directed |
|---|---:|---:|---:|---:|---:|---:|---:|
| p907 | 16096.33 | 16097.76 | 16100.97 | 16146.98 | 16345.30 | 16237.73 | 16149.92 |
| Same cycles, sequential chains | 16096.35 | 16097.47 | 16100.51 | 16147.72 | 16345.48 | 16237.22 | 16149.77 |
| o555, four choices | 16098.13 | 16106.41 | 16102.36 | 16195.51 | 16346.38 | 16239.73 | 16159.47 |

The mean residual after 11 rounds was 53.5 rows. Nine
rounds left 138.4 on average. A single path per center
with the same eleven rounds had a sequential-chain
cost of 16,151.27. A six-path search on the eight pilot
matrices nearly doubled candidate examinations to save
less than a bit. The p907 rule ended up very close to the
target. Its estimate on the older objective is 16,222.73.
Physical power and overall speed remain unmeasured.

## Reproduction and safeguards

Scratch programs, plus the 12.8.93 repository build and
13.4.92 worker rebuild with sm_90a.

```sh
python3 pverify.py p907
python3 pcode.py p907 u775
python3 pstream.py && python3 pstreamgen.py p907
python3 pemb.py
bash pmath.sh p907
cd power
g++ -std=c++17 -O3 -march=native -fopenmp -Wall -Wextra -Werror -I../hdiag -I../p907 -fno-strict-aliasing pverify.cpp -o pverify
./pverify 120 122
./pverify 132 140
./praw 139
```

- A transposed ownership experiment originally left the
  wrong first 32 bits unavailable. A duplicate-label
  assertion caught it. Correcting those bits and rerunning
  gave a marginal difference. p907 uses contiguous buckets.
  Scalar and extracted packed-word calculations agreed on
  every chosen row for the 40 matrices. Six more cases on
  artificial matrices including ties, extremes and buckets
  with correlated distances passed under bounds and
  undefined behavior sanitizers. Removing the free-set
  update or perturbing a publication slot failed as expected.
- Compared 67,108,864 compressed row distances with direct
  XOR references on four real weight matrices. The two
  embedding grid lengths covered all 25,344 launch and
  length combinations from one through 12,672 input tiles.
  Both members of each pair visit the same tiles, with no
  repeats or missing input blocks across 321,184,512 visits.
- Event and graph simulation covered 405,504 schedules,
  1,216,512 bundles and 27,574,272 hidden subgrid launches,
  with and without capture for the bundles and the new
  model preparation. Three missing-wait controls each
  caused an assertion. These tests model the dependencies.
  Only a device run can confirm scheduling and capture.
- Eight standard digests, six prefixes, three extra Rust
  comparisons and all 512 public outputs agreed using
  the new permutations. Separate staged host tests passed
  eight standard and eight tiny cases.
- All 19 common device kernels remained byte-identical to
  u775 on each toolchain. The ten new or replaced kernels
  have no calls or stack storage. The proposal kernel uses
  40 registers and contains 24 packed VIADDMNMX.U16x2
  instructions on both builds. A separate clean checkout
  reproduced all 29 native kernels on 12.8.93.

Keep the row-order hypothesis separate from the primary
submission. A previous 0.429% improvement to a distance
estimate [failed to move the score](result129.md).
