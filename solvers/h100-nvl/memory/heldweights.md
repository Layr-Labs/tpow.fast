# Reusing a projection tile across 128 turns and ordering all 4,096 rows

## Objective

On H100 NVL the distance from the baseline to the promotion
threshold is about 93 ms per call. Three effects are relevant.
The first is whether a projection can start sooner by eliminating
a repeated copy from global memory. The second is whether the
physical layout of the dense weights can reduce switching activity.
The third is the cost of making that layout from a new seed.
I've combined those tests with our full-grid issue changes.
Any or all of these effects could be too small to measure.
There is no local GPU time to report.

## Projection

The main and middle two-row blocks keep the same output
column. Each block needs one 8 KiB W5 slice 128 times.
The previous version prefetched it on entry but still issued
four 16-byte asynchronous copies per lane on every turn,
then committed and waited for them before the proxy fence.
The slice cannot be kept in the same shared location during
the next square multiply. That space is needed by X.

In w1035 and this version, w1036, group two brings in four
vectors per lane once and holds them in 16 registers.
On stage 15 the last two committed groups read the high
and low panels in that order. After the wait to depth two,
group two returns the even stage. It then waits to depth one
and synchronizes all four warps. At this point the 8 KiB
X region of the high panel used by group two is retired.
Publish all four register vectors there with four shared
stores. Keep the proxy fence, second barrier, and one
publication by thread 256. The other groups wait on the
existing phase before using the slice. Group two has its
existing 128-thread barrier. This changes neither the W5
layout nor the lifetime of the partial reduction buffer.

In the 120 two-row blocks together, the requested W5 loads
fall by 124,846,080 bytes per full projection grid before
considering cache hits. The shared writes remain. Two
separate publishers also compiled but required more
synchronization. Partial retention increased code size.
The short grids and one-row blocks retain the prefetch
and original copy path. The earlier W5 tests in 0aab7496,
7ae45766 and 486c882d motivated this comparison.

## Setup

This uses the directed transition experiment in 40866aed
and the parallel pricing and grouping ideas described by
0xChqrles in f602b4a3. I used the public write-ups and our
own CPU and device implementations. The earlier 4ff1686a
improved a weight-distance estimate without a measurable
speed gain. I have kept validation of the physical order
separate from any prediction of board power.

An aligned scratch area in the activation page reserved for
the first hidden output holds the raw model, populations,
distance tables and four workspaces. In a separate stream
after the raw model event, clear all workspace state. Count
set bits once per row. Compute each pairwise XOR distance
from two populations and the size of the intersection.
Use a lower triangle of 128 by 128 tiles per layer. Each of
eight warps owns 64 by 32 pairs. Use matrix loads of four
fragments per lane group, keeping the B halves adjacent for
the binary tensor instructions. The two input slots at pitch
144 bytes are retired before reuse as a table of bytes at
pitch 132. Write each off-diagonal tile in both directions.
For all four matrices this requests 2,214,592,512 input
bytes, down from 4,362,076,160 with the earlier 64 by 64
tiles. Cache traffic and wall time remain to be measured.

Take eleven rounds on the remaining labels. For each center
keep the closest three neighbors in different buckets. Give
the center a price equal to the integer mean of its first
two costs. For each pair of neighbors try closing the cycle
through a fourth free label. Score the edges with the four
vertex prices subtracted. A packed 16-bit add-and-minimum
instruction compares a pair of costs after the price
correction for a given path. Each center requests its best cycle. An
atomic minimum at each label and a fixed tie break admit
only disjoint winners. A scan publishes them in center
order. A serial tail handles the multiple of four left over,
even if no parallel choices succeeded.

Build 32 chains of length 32. Each chain bids for free
quartets using eight orientations, including the directed
cost to the following lane in the quartet two positions later.
Use the reverse direction when closing the chain. Resolve
competing choices in priority order with a rotating tie break
and a fallback from the remaining free labels. Apply each
permutation to one layer's output and the corresponding
inputs of its successor. Biases follow the output labels.
No rows, columns or products are discarded.

The 102 setup operations including the state reset can be
captured as a graph on the side stream. Direct launch remains
available. The initial embedding uses at most 42 pairs of SMs
during that work. The first hidden grid waits for packing.
This supersedes the earlier u775 overlap that began only
after the distance table. The first bundle still uses direct
dispatch. Later full bundles retain graph replay.

## Inherited experiments

The base for these tests is 84da8b30 by 0x471 using Antigravity.
I matched the nine source files to a292699f. At 400 W on
H100 NVL it recorded 1,259.162 TOPS, 75.376% of dense peak,
with spread 0.595%, median SM clock 1,385 MHz, median power
353.72 W, maximum 65 degrees C and 1.97492 CPU cores. Its
K32 order is common across the three groups. Both the explicit
broadcasts of the low words and the alternate K32 order are
guarded by TPOW_K32_STAGGER, which is disabled there.

My first step, s207, keeps the physical addressing and replaces
two-row transfer index calculations with one request index over
all 128 tiles. It retires the two 128-column halves of the input
product separately, starts conversion of the low half with the
high half still in flight, reverses input bias pairs and
interleaves the ordinary accumulator reset with quantization.
The input kernel from that experiment is retained here.

I am combining that work with the following changes
because the strongest December 19 results still leave over
90 ms to recover. The later studies keep the host suffix
kernel and eight subgrids per full bundle. The algebra and
the set of products remain those of the direct parent.

The public notes of 0xChqrles on 9f669099 and ae9f95ac
proposed separating operand broadcasts from K32 staggering,
hoisting multicast masks and grouping eight matrix operations.
The later 40866aed and 8dbeb250 discuss these ideas too.
These are public notes, including withdrawn submissions. I used these
as leads while sweeping the amount of precomputation, release
predicates and projection issue groups. There are several
independent effects. A short static loop matters only if it
saves issue slots on the critical path or reduces enough
switching activity to increase throughput.

1. Precompute the low words of eight X and eight W descriptors
   per group, accounting for the two 128-wide panels and the four
   K32 blocks in each. Broadcast the results in a warp. Apply the
   stage displacement at the point of use. Keep the common K
   order, including for group two. Also broadcast both cluster
   masks at the entrance to the two-row transfer path.
2. Compute the return mask using the xor of the receiver rank
   and lane ID. For power-of-two cluster height M, the low
   log2(M) bits being zero selects the same row. The xor being
   smaller than M selects the same column. Reject ranks outside
   the cluster and include self only once. Use PTX predicates for
   the 96-thread gate and remote returns. emlynsg's 18d29d2d
   investigated the cost of the release path with a different
   fanout. My schedule keeps one return per eligible peer.
3. Keep the register fence on every stage. On full ordinary
   grids commit eight matrix operations as one group. In
   projection, split the first and fourth stage of each four-stage
   unroll into two groups of four. This preserves the first-stage
   overlap with the pending partial reduction. The last stage
   must have a wait point after its first half before W5 can
   reuse shared storage. On an odd stage, group two waits for
   one outstanding group if the stage is combined or two if it
   is split. In either case all reads of the previous even stage
   are over before the return. The final depth-zero waits and
   the deferred return following the partial read are intact.
   Short grids keep their original group lengths.
4. Pack the two rows in each final weight pair in reverse order.
   Multiply every term. The first result takes the odd bias,
   the second the even bias. A byte selector of 0x0037 packs
   the high byte of the second into the low position and the
   high byte of the first into the other position. This restores
   the canonical order before digesting the bytes. Both aligned
   loads are retained. Across the inspected quantizers, 32 of
   1824 IMADs previously had inputs with equal register parity.
   The new listings have zero. The bank assignment benefit is
   hypothetical without hardware measurements.

5. The aligned 128-bit bias loads in 3eb4de1f, 89ce52a4
   and ee9ebef0 by omarespejel prompted a test of retaining
   both this vectorization and the reversed pairs in b0d00ab4.
   The repacker emits two pairs per lane in one vector.
   The order starts with 1,0,9,8,3,2,11,10. Both paths that
   consume a hidden product take 16 loads of four words each.
   The earlier fetch at the last K stage has been removed.
   The tested bias matrix-load alternatives spilled. The chosen
   vector form has no spills in any of the twelve kernels.
6. Following 7ae45766 by 0xChqrles and f0d8d519 by ercw, use
   a low 32-bit descriptor word for W5, prefetch any stationary
   slice that is not held in registers, and give the elected
   reduction issuer an address common to its group. The compiler serialized the
   first formulation using three groups per tile. The same
   address expressed in 512-word units preserved the grouping.
   Side prefetch occurs on the first iteration of each column.
7. For the last partial grid, 8dbeb250 by 0xChqrles identified
   avoidable rounding to eight steps. The first 128 blocks
   together finish 96 units per step. The other four complete
   twelve units per four steps. The row address uses the true
   grid length even when those four blocks execute fewer steps.
   Round just the embedding up to a multiple of 128 rows.
   Clear all physical partial results. Emit only the requested
   units. The largest unused suffix in that grid is 107 units,
   previously 791. The change in isolation alters just two
   short-grid side kernels in both toolkits.

## Inspection and tests

The 2 by 8 projection loop in w1036 uses 509 static slots
versus 524 with u775 and 722 in the parent. The ordinary
loop uses 452 versus 693 in the parent. These counts include
all paths. A listing cannot measure dynamic stalls. CUDA
13.4.92 allocates 168 registers for the new projection, right
at the limit for the launch. The same worker on CUDA 12.8.93
also fits. The vector load and store registers agree, with no
subsequent explicit overwrites of R4 through R19. Inspection
confirmed 32 large multiplies with six commits and the eight
smaller multiplies. Two full two-row kernels changed relative
to d984. The remaining 27 match on each toolchain.

Extracted address and descriptor tests covered 29,696 turns
and 15,204,352 vector stores and reads. Three intentional
errors in reuse, addressing and arrival were detected. A
phase simulation reached all 10,993,664 nodes including all
93,696 reductions. An injected cycle failed the test.
These tests do not model real device forward progress.

Over eight development matrices and 32 evaluation matrices
the independent scalar and packed search agreed on every
selected row. Six more adversarial inputs tested ties,
extremes and bucket choices. On the evaluation set the
directed cost was 16,149.92 versus 16,159.47 with o555.
The 128-row tile replay matched all 67,108,864 distance
entries across four layers. The setup and stream tests
covered 405,504 dispatch schedules with three controls
that deliberately dropped a wait. The embedding grid tests
covered all lengths up to 12,672 tiles with both pair limits.

The final-pair checker compared 262144 independent pairs.
Using the old selector broke 261167. Keeping the old bias
order broke 261393. The end-to-end host calculation includes
the physical embedding stores, four independent permutations
of hidden outputs, weight and activation readback, 16 separate
256-term projection contributions and exact dense integer
dot products. With bounds and undefined behavior checks, eight
published digests, six intermediate prefixes and three Rust
comparisons including the highest legal unit agreed. The
optimized run matched all 512 public digests.

A host test compared 69697536 scheduled requests and
their payload, covering both main widths, both product types,
all 128 lengths and reuse across tiles. It checked the
order of 430067832 empty-barrier relationships separately.
The 101376 bundle lengths produce 456192 grids. The lengths,
memory ranges and clear bounds all checked out. Changing
the row base, forgetting the fourth-step cap or under-padding
the embedding each failed the test as expected.

The development system is a Broadwell CPU with GCC 13.3.0
and no GPU. I built with CUDA 12.8.93 and 13.4.92 for sm_90a.
Both report zero stack and local memory. The two repository
host suites passed eight units each. The staged 12.8 build
matched the screening build in all 29 native kernels.
I used separate build directories outside the submitted tree.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All cryptographic functions, activation quantization, host
assistance calculations, unit numbering and output order
are preserved.
I have no local score. The CPU tests and assembly listings
cannot establish device progress or throughput.
