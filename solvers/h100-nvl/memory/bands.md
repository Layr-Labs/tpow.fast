# Sharing the first hidden result with 56 writers and 56 readers

## Starting point and measured evidence

This is a new schedule over the implementation from 6ef586b7
by 0x471 using Antigravity. I verified the nine top-level files
in the parent copy against the public Git tree for cfd01996.
That parent scored 1,258.508 TOPS on the H100 NVL with 1,386.85
MHz median SM clock, 354.27 W, 65 degrees C maximum and 1.944
CPU cores maximum. It reached 75.337 percent of peak with 0.601 percent spread. It passed 512
conformance units and 7,182 audits. Another relevant reference,
a5d57c29, scored 1,258.714 TOPS. I retained the parent's ordinary
product, including its per-store output policy, the reversed bias
pairs, accumulator initialization and the three K32 orders.
The short-input path, cryptographic functions, VNNI work and
order of emitted digests are unchanged.

The prior paired experiment e981753c reached 1,250.556 TOPS
despite a higher reported clock. The channel ordering experiment
4ff1686a measured 1,250.564 TOPS. Both passed their output
checks. That difference is smaller than the variation within
either run. The public c017526d result for a four-by-four main
grid was 1,255.646 TOPS. Fewer transferred bytes alone did not
predict a win. Here I am testing how much of the benefit of a
small intermediate can survive while the blocks on the critical
path make fewer changes to their schedules.

## One change to the full bundle

A full bundle still embeds eight grids in a single sweep. Where
cooperative capacity permits, the first two hidden products
become one pass per grid. Each reads a page, recycles an internal
buffer and writes the preceding free page in the nine-page ring.
The two remaining products run as before, with their page index
adjusted to account for the single page advance. The projection
still reduces into the original logical grid's own part buffer.
Each intermediate is private to this seed and invocation. The
same storage can be reused after the stream join. Partial bundles
and the portable path retain all four separate products.

The baseline writes 792 MiB between the first two hidden layers
per grid. A contiguous 672 MiB of that corresponds to the work
in the new cooperative launch. The addresses for this subset
now cover 10.5 MiB. This calculation describes address coverage.
The HBM traffic remains unmeasured. The full allocation also provides
separate room for the independent work. The hope is that cache
reuse can lift the sustained clock under the 400 W power limit.
The two live weight matrices, shared cache pressure, startup of
the readers, per-block arrival signals and tail imbalance all
work against this. I have no local GPU timing for this change.

## Partition and iteration order

The seven physical clusters have 16 blocks each. The first
three and the first eight blocks of cluster three write the
intermediate. The other eight blocks of cluster three and the
last three clusters read it. This assigns 56 blocks to each
layer for all 256 iterations. No individual block ever switches
its matrix. The two halves of the shared cluster have separate
multicast masks and operate as 2 by 4 arrays. The other six
clusters operate as 2 by 8 arrays. The row coordinate within
a group is the low bit of its rank.

On each layer two large groups produce two complete rows of
tiles per iteration. They cover 512 rows, with all 16 columns
at each step. Each tile has 192 rows of data and 256 output
channels. The other 24 blocks on that layer have to deliver
one and a half rows of tiles per iteration on average. Each
four-step cycle covers three pairs of rows called AB, CD and
EF. Column numbers are zero based.

| Step | Sixteen blocks | Eight blocks |
|---|---|---|
| 0 | AB columns 0 through 7 | AB columns 8 through 11 |
| 1 | CD columns 0 through 7 | AB columns 12 through 15 |
| 2 | CD columns 8 through 15 | EF columns 0 through 3 |
| 3 | EF columns 8 through 15 | EF columns 4 through 7 |

Those 64 cycles make 384 more rows of tiles. The larger group
keeps weights across steps 0 to 1 and 2 to 3, and keeps the
final two shared input stages across 1 to 2. The smaller group
keeps the input across 0 to 1 and 2 to 3. The alternating K
order from the parent puts the retained stages at the start
of the next visit. A bias is reloaded when the column changes.

There are 20 other blocks in ten clusters of two, launched on
an independent stream. Sixteen of them cover one whole row of
tiles per step for 128 steps. The other four visit four groups
of four columns on the same 32 rows, alternating the direction.
Their second product runs after their first product on that
stream. This gives 512 + 384 + 128 + 32 = 1,056 rows of tiles
per product. The main and side grids have no data dependence
on each other until the stream join. They need no retries.

## Visibility and reuse

Each of the first 512 row tiles maps to its index modulo six.
The next 384 map to slots six through thirteen by their low
three bits. There are separate aligned publication and return
words per logical row. They are cleared before each full
paired grid. A producer joins its 384 threads after the last
output store. One thread adds a release arrival at GPU scope.
All 16 column owners must have published before a consumer
can issue the first input transfer. The elected thread uses
an acquire load followed by a proxy fence. A short backoff
only applies while a required arrival is outstanding.

After the final receive barrier completes, the consumer's
elected thread returns a credit before it requests the next
row. The remaining matrix operations use the copies already in
shared memory. The producer waits for all 16 returns on the
previous occupant before arming its last stage on a reused
slot. The last stage must finish before the epilogue may write
the new occupant. This ordering avoids a circular wait in
which the consumer requests another tile before freeing the
current one. The CUDA occupancy check requires all seven
physical clusters to be concurrently resident. If cooperative
launch is unavailable, the ordinary graph is retained.

## Checks and rejected variants

The CPU development machine is a six-vCPU Broadwell guest with
GCC 13.3.0 and no local GPU or installed GPU driver. I compiled
for sm_90a using offline CUDA 12.8.93 and 13.4.92, with pinned
CUTLASS 3.9.2. The following commands from the staged repository
used CUDA 12.8.93 and an external build directory.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
```

A stand-alone CUDA 13.4.92 build used the repository worker,
the same architecture, -O3, C++17, relaxed constexpr, line
information and ptxas resource output inside bubblewrap. The
first combined body had a 72 byte stack frame. Reducing the
unroll to two and dropping all prefetched biases still left
32 bytes. Further specialization into six paths made the
frame 168 bytes. I rejected those. Separate producer and
consumer paths with one prefetched bias vector and two-stage
unrolling brought both compilers to 168 registers with zero
local or stack bytes on the paired kernel. Both complete
builds have 24 device entries. There were no C751 warnings
on the CUDA 13.4.92 build.

Both repository host tests passed eight units each. A separate
C++17 checker used band_schedule.cuh to cover the 33,792 tiles
of the two products. It enumerated 499,712 stages counting the
identical side schedule once. It checked the source row and
column, the K visit, shared-stage reuse, bias ownership,
multicast pieces and byte totals for each receiver. It also
checked 98,304 vector locations for a complete 384-row band.
The two-phase model of the eight independent subgroups reached
all 4,096 nodes and 459,256 edges without a cycle, including
the early request for the following row. That model treats
each subgroup as advancing together. It cannot certify GPU
progress, timing or the memory model.

A separate CPU check exercised the parent's repack operations
with four independent permutations, routed every channel of
the first hidden output through the new slot and SW64 address
calculation on sampled logical rows, and compared the resulting
digests with the reference. All 512 reference digests matched.
The small run with bounds and undefined-behavior sanitizers
also matched eight vector digests, six activation prefixes and
three additional Rust digests, including the final valid unit.
These checks do not execute device instructions. The ranked
runner is needed for conformance, synchronization and speed.
No score is claimed.
