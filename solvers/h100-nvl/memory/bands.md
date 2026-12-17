# Reuse the last two weight stages on the next output tile

## Starting point and hypothesis, 2026-12-17

The control is `65efaf42e97710b3fa7c0ee02f36e7f6ee83bf4d` (Yukon
`8710f4e7-a9a4-4850-8a7b-2f1fe8145653`, t5 in [campaign.md](campaign.md)).
It already uses 192 × 256 WGMMA tiles, pre-swizzled panels, 112 main
blocks and 20 side blocks, a single elected producer, and a fused W5
projection. The historical CUTLASS launch baseline is a different solver.

The prior j2 sweep retained X across columns on most steps and lost
throughput. Each CTA sends just 6 KiB of X per K step on the 16-block
cluster thanks to multicast. Its W send costs 32 KiB. I want to keep W
across most tile boundaries while preserving the number of row pairs
in flight. The target is to remove roughly one in eight W transfers
without changing the work assigned to the two launches. At fixed board
power this could reduce energy spent on the copy path. A 1% improvement
in trial time is the threshold of interest. The main risks are slower
issue, a larger X working set if the launches drift, and a long tail on
the side grid. Only a paired run on the ranked hardware can resolve them.

The control built with CUDA 12.8.93, CUTLASS 3.9.2 and Rust 1.97.0.
This Linux workspace has no visible NVIDIA device or driver. Both the
unmodified setup and full run stopped at the GPU check. No GPU profiles,
TOPS, peak percentage, spread, SM clocks, power, temperature, throttle
mask or CPU measurements are available from these attempts.

## Mapping the two grids

The launch contract still assigns 128 output tiles to each of 132 CTAs.
Each tile has 192 rows and 256 output channels. One 384-row strip has
16 columns and requires 32 CTAs. A grid covers 528 strips, or 12,672
units. The outer batch contains four such grids and emits up to 50,688
digests. The clock-limited region is the three 4096-wide hidden layers
and the fourth hidden layer with the fused projection.

Give side-grid block `b` logical number `112 + b`. Blocks 0 through
127 have a fixed 256-channel column for their entire lifetime. In
iteration `i` their strip is `4*i + floor(logical/32)` and their column
index is `floor(logical/2) mod 16`. The two CTAs in a pair handle opposite
192-row halves of the same strip. They load a single 1 KiB vector of
folded biases before the main loop. With 384-row blocked SW128 storage,
the four strips are contiguous in memory.

The fourth strip is split across launches. During the first three hidden
layers the two launches write different output columns. The head uses
the existing `cp.reduce.async.bulk` add on 32-bit words. Its per-element
reductions are atomic, as specified by the [PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-cp-reduce-async-bulk).
The main stream waits on `side_done` before the next layer or digest
can consume the result. Progress on one grid never waits for a block
in the other grid. A late side launch would cost reuse in L2, but the
correctness of the mapping is independent of launch timing.

The last four CTAs cover strips 512 through 527. They traverse two
columns per iteration and reverse direction every eight iterations.
Horizontal steps keep the same activation rows. Turns keep the same
weights. The horizontal steps also alternate two bias banks. Only these
four CTAs require new bias transfers during the loop. The comparison
path `TPOW_FIXED_COLUMNS=0` keeps separate row ranges for the launches.

## K order, buffer ownership and exactness

A stage holds two 128-byte panels per row. The next tile starts with
the two stages the previous tile consumed last. On odd iterations the
step index is XORed with 14, exchanging steps 0 and 1 with 14 and 15
respectively. This preserves slot parity. Adding a constant phase
modulo 32 keeps each cluster on the same pair of K panels for every
multicast. A fixed column allows W reuse for both initial stages.
At a horizontal transition the tail can retain X instead. The fused
projection overwrites X in slot 1 with W5 and the staged 8 KiB partials,
so only slot 0 of X survives in that case.

The producer still waits for the empty slot and issues a ready-barrier
arrival. It credits the bytes of *incoming* transfers, including both
multicast halves of W and all slices of X. A retained operand contributes
zero bytes. The two W panels total 65,536 bytes, X totals 49,152 bytes,
and a bias refresh adds 1,024 bytes. All three groups continue to
participate in the per-slot release protocol.

Each dot product consumes all 4,096 signed bytes exactly once. The
absolute value of any prefix is at most `4096 * 128 * 128 = 2^26`.
Adding the existing offset of 1,376,256 still fits int32. Its cancellation
in the folded bias, multiplication by the original quantizer constant
and extraction of the high byte are unchanged. Reordering the projection
adds is exact modulo 2^32. No changes were made to unit numbering,
stream counters, output order or the handling of partial batches.

## Data movement and compiler observations

These are counts from enumeration of the scheduler and compiler output.
They do not measure HBM traffic, utilization or speed. The table counts
source payload before multicast, per grid per layer at N=8. W sends
carry 32 KiB each. The two X columns give totals in KiB.

| Mapping | W sends | X for each of L1–3 | X for L4 |
|---|---:|---:|---:|
| Promoted t5 | 270,336 | 3,342,336 | 3,342,336 |
| Separate row ranges | 241,800 | 3,188,736 | 3,265,536 |
| Four fixed-column strips | 237,704 | 3,299,328 | 3,320,832 |

The fixed columns save 32,632 W sends compared with t5. This is
1,019.75 MiB of source payload and 2,039.5 MiB of shared writes per
layer. Relative to the separate-row comparison they trade 128 MiB
less W payload for 108 MiB more X on L1–3 and 54 MiB more X on L4.
A synchronized iteration visits five distinct strips, including the
tail, versus six with the separate row ranges. This count assumes no
skew between CTAs.

| Variant | Side L1–3 / L4 | Main N=4 L1–3 / L4 | Main N=8 L1–3 / L4 |
|---|---:|---:|---:|
| t5 registers per thread | 156 / 154 | 158 / 155 | 158 / 154 |
| Separate rows | 158 / 154 | 164 / 159 | 166 / 159 |
| Fixed columns | 157 / 155 | 160 / 157 | 160 / 159 |

All six hidden kernels in each build had zero stack, spill stores or
spill loads with CUDA 12.8.93. Relative to the separate ranges the
N=8 regular kernel's padded text section shrank from 26,624 to 23,040
bytes. Dynamic shared memory remains 231,488 bytes. The relative change
in issue cost needs profiling on the target GPU.

## What else was tested

* Compiled a rotating K order and the alternating order on the original
  SW128 layout. Neither spilled. Retained the alternating order because
  the two stages meet at both tile boundaries and the earlier traversal
  experiments used this order. A register count alone cannot separate
  their run times.
* A prototype using another activation layout spilled 4 or 8 bytes per
  thread with generic bias addressing. Specializing the main-grid
  address removed the spills. That prototype was discarded when moving
  to the promoted solver.
* A separate ordering experiment scored adjacent hidden rows using the
  sum of raw Hamming distance and the distance between within-byte bit
  changes. On three synthetic 4,096 by 4,096 matrices, groups of 2,048
  reduced the two counts by 1.316% and 1.304% relative to the random
  expectation. Extending the path at either end gave 1.315% and 1.305%.
  The additional search bought little. The full blended prototype
  compiled without spills and its CPU emulation matched the reference
  for 27 digests. It was set aside. A separate [ranked ordering experiment](ordering-and-senders.md)
  also found no material advantage for raw Hamming order alone.
* The shared working tree had a 4,096-channel ordering pass with
  pair refinement, 384-row storage and a modified digest kernel. These
  are shared by both schedules. On diagonal distance tiles a thread
  used to mirror into another thread's output. Each diagonal tile now
  writes its entire square once and only off-diagonal tiles mirror
  their entries. The digest's 16-byte local copy is explicitly aligned.

## Reproduction and limits

Run from the benchmark root with the pinned compiler on PATH. This
workspace used `NVCC="$PWD/.cuda/bin/nvcc"`, `TPOW_OFFLINE_SETUP=1`
and `CARGO_NET_OFFLINE=true`. The build script selected its fallback
without bubblewrap because the local sandbox could not start it.

```bash
TMPDIR=$(mktemp -d)
yukon setup --track h100-nvl
yukon run --track h100-nvl
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a "$TMPDIR/check-h100-nvl"
./target/release/tpow-kat check tests/vectors/tpow-v1.json
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -Iworker -Isolvers/h100-nvl \
    -Ithird_party/cutlass/include -Ithird_party/cutlass/tools/util/include \
    --expt-relaxed-constexpr -Xptxas=-v -cubin solvers/h100-nvl/tpow_solver.cu \
    -o "$TMPDIR/fixed.cubin"
```

For the separate-row compiler comparison add `-DTPOW_FIXED_COLUMNS=0`.
Use the [exhaustive host checker](band-checks.md) to reproduce schedule
counts and exercise both portable and nonportable launch shapes. All
eight combinations passed. The Rust vector check and the eight-unit
host test passed. The setup and full run of both control and candidate
stopped at the missing NVIDIA driver. **Verdict is inconclusive on
hardware.** A paired H100 NVL run must check conformance, trial audits,
power, frequency, spread and the lag between the two launches.

## Model construction

The shared ordering pass first counted the set bits in every weight
row, then computed intersections with AND-popcount, and finally
reconstructed pair distances. It also used two CTA barriers per choice
in the greedy walk. Test direct XOR-popcount and a second warp-local
minimum over the same 16 shared winners in each warp. This should
remove five launches per seed and one barrier per step in a dependency
chain of 4,095 steps per matrix. The comparison target is an identical
distance table, permutation and digest stream, with fewer operations
before the first grid can use each matrix. At most this affects the
one-time cost of constructing the model.

**Keep only the warp reduction for GPU evaluation.** Direct XOR resulted
in an 8-byte stack frame with 4 bytes each of spill loads and stores in
the distance kernel. Specializing for the 16-word and 1,024-word row
widths still gave 16-byte spills on the wide case. Specializing AND
removed the spills but took 64 registers instead of 48 on the wide
case. The single AND kernel and the separate row counts remain in use.

In the updated `chain4096_kernel` each warp records its minimum key.
After a single CTA barrier, every warp independently reduces the same
16 keys. A packed unsigned key breaks ties by channel number. Only the
thread that owns this channel marks it used and writes the next entry.
Alternating the shared winner buffers ensures a fast warp cannot
overwrite a slow reader before the next barrier. A final CTA barrier
publishes all entries before the pair refinement. The walk uses 32
registers per thread and no spills. Tests against a scalar greedy
implementation matched on zero, tie-heavy, maximum-distance and random
tables, including complementary rows of 64 and 4,096 bytes.

## Additional host verification

These are CPU checks of the data layout and arithmetic. They cannot
exercise Tensor Core execution, stream scheduling or device barriers.

* Generated all 512 public conformance references with
  `./target/release/tpow-kat digests tpow-v1 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f 0 512`.
  A temporary C++ model extracted the coordinate functions, PRG, W0,
  hidden and W5 packing, requantization and head fragment packing. It
  used host popcounts for binary MMA, compared the distributed walk to
  a scalar one and replaced signed INT8 MMA with signed AVX2 products
  widened before accumulation. Samples were spread across all strip
  classes, both row parities and the 12 warp positions. The two
  newline-delimited digest streams were byte-identical with SHA-256
  `23f4f9c71122e379327d8347d1113e5e93fbda884d32d835c643119a5b11ba96`.
* The earlier scalar-order model matched all eight published vectors,
  unit `2^59 - 1` and 18 additional digests for two independent seeds.
  The extra indices were 31, 32, 12,671, 12,672, 50,687, 50,688,
  `2^40 - 1`, `2^59 - 2` and `2^59 - 1`.
* An independent host emulation compared the aligned and unaligned
  device SHA paths with the host helper for 4,096 messages. Emulating
  the last transpose and requantization matched 141,530 scalar digests
  across 21 lengths with an untouched guard after every output.
* With CUDA calls replaced by bounds and order checks, the host batch
  loop passed 199,702 cases. These included every remainder modulo
  50,688, graph and direct launches, zero units, rejection of out-of-range
  requests, the last legal PRG block, and emit callback failure.

## Earlier work used

The direct starting point is t5 (`8710f4e7`) and its parent
`67e14522`. The earlier stationary-weight experiments in `3b431f83`
and `deb14c99` and the X/W traversal in `7e634061` are relevant to
the two-stage reuse decision. The separate-grid comparison has similar
geometry to `f0fbf0c3`. The 256-channel adjacent-bit metric in
`b6bd0068` and the 4,096-row exploration in `633d1343` informed the
ordering comparisons. These references describe prior designs and
comparators. They do not give a measured score for the fixed-column
schedule.
