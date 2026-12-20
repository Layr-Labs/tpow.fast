# Full-grid register scheduling, paired bias loads and a finer final grid

## Starting point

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

I am combining that unranked work with the following changes
because the strongest December 19 results still leave over
90 ms to recover. The later studies keep the host suffix
kernel and eight subgrids per full bundle. The algebra and
the set of products remain those of the direct parent.

## Kernel changes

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
   All tested matrix-load alternatives spilled. The chosen
   vector form has no spills in any of the twelve kernels.
6. Following 7ae45766 by 0xChqrles and f0d8d519 by ercw, use
   a low 32-bit descriptor word for W5, prefetch its stationary
   slice on entry, and give the elected reduction issuer an
   address common to its group. The compiler serialized the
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
   previously 791. The change touches only two short-grid side
   kernels in both toolkits.
8. The spare page after the embedded subgrids can hold the
   model scratch until its first use as an output. After
   producing all weights and the distance table, enqueue
   selection and packing on the side stream. Embedding the
   first bundle on the main stream needs only W0 and b0.
   The main stream waits on packing before the hidden layers.
   Issue that first bundle directly. Graph replay remains
   available on subsequent full bundles. This also follows
   the overlap idea in 8dbeb250. This implementation keeps
   one model generator, the existing suffix join point and
   the existing host budget.

## Evidence and bounds of the tests

The 2 by 8 full kernels have the following static loop sizes
under CUDA 13.4.92, including all paths from the backward
branch target to that branch. Each contains 32 dense
IGMMA.64x256x32 instructions. The units are instruction slots.

| Worker | Ordinary | Projection |
|---|---:|---:|
| 84da8b30 | 693 | 722 |
| s207 | 559 | 645 |
| c403 with descriptor and mask broadcasts | 487 | 580 |
| k506 with release and grouping changes | 458 | 560 |
| y523 with final pair exchange | 458 | 560 |
| h695 with two bias pairs per load | 452 | 550 |
| u775 including W5 and dispatch changes | 452 | 524 |

In both toolkits the full ordinary commit positions are
8,16,24,32. The corresponding waits are 0,1,0,0,1,0.
Projection has 4,8,16,24,28,32 with waits 0,1,0,0,2,1,0
before W5. One accumulator base covers the 32 multiplies.
I rejected register-fence removal and the variable first-stage
split because they induced serialization or stack traffic.

The descriptor checker compared 368640 pairs over shared bases,
warpgroups and lanes. The mask checker compared 98304 pairs.
The two-row request test covered 950272 transfers including
retained slots, bias lifetimes and barrier phases. The roles
and group simulator covered 39936 thread roles and 196608
matrix operations. A dependency graph for each product type
included 499712 requests and 3342336 peer paths. All 10493952
ordinary vertices and 10931200 projection vertices could
complete. Controls that dropped a warp, left an extra group
outstanding or introduced a cycle failed as intended.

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

The stream test replaced CUDA submissions in the extracted
dispatch code by a three-component vector clock. All 202752
direct and replay schedules passed. Removing each of three
waits in turn broke the required order. Graph capture,
effective overlap, and the instructions' latency have to be
verified on the device. Any performance effect could be smaller
than the variation across calls.

The development system is a Broadwell CPU with GCC 13.3.0
and no GPU. I built with CUDA 12.8.93 and 13.4.92 for sm_90a.
Both report zero stack and local memory. The two repository
host suites passed eight units each. The staged 12.8 build
matched the screening build in all 22 native kernels.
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
