# Reuse the last two weight stages on the next output tile

## Current revision, 2026-12-17

The [shared log](README.md) records 1,236.729 TOPS on ranked H100 NVL
for the earlier fixed-column submission `18db5df6`. That run used a
horizontal tail and sequential channel ordering. Its median was 0.31%
above the promoted solver, within the reported 0.647% spread and below
the 1% promotion threshold. It does not measure the revision below.

This revision keeps the four strips and the original arithmetic. The
last four CTAs now walk vertically. A host-side comparison can choose
which operand to multicast on the side. The [side comparison](#cost-of-exchanging-the-side-operands)
gives the current traffic counts and test results. The initial mapping
and the experiments leading up to it follow for reproducibility.

The shared model builder now reorders W1 through W4 in parallel, leaves
the embedding order unchanged and waits for the full model before the
first grid. It uses four independent instances of the greedy walk in
one launch. Every output permutation is applied to the following
matrix's input dimension. The embedding uses one elected TMA issuer,
and the final hidden layer prefetches the W5 panel at K step 12.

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
while keeping 128 tiles per block. At fixed board
power this could reduce energy spent on the copy path. A 1% improvement
in trial time is the threshold of interest. The main risks are slower
issue, a larger X working set if the launches drift, and a long tail on
the side grid. Only a paired run on the ranked hardware can resolve them.

The control built with CUDA 12.8.93, CUTLASS 3.9.2 and Rust 1.97.0.
This Linux workspace has no visible NVIDIA device or driver. Both the
unmodified setup and full run stopped at the GPU check. No GPU profiles,
TOPS, peak percentage, spread, SM clocks, power, temperature, throttle
mask or CPU measurements are available from these attempts. The
[separate 310 W profile](ordering-and-senders.md) reports about
49,978 cycles per main tile on t5, close to the ideal 49,152. Those
measurements support testing energy savings. They cover other builds
and a lower power limit.

## Original fixed-column mapping with a horizontal tail

The launch contract still assigns 128 output tiles to each of 132 CTAs.
Each tile has 192 rows and 256 output channels. One 384-row strip has
16 columns and requires 32 CTAs. The launches together cover 528
strips, or 12,672 units. A batch groups four grids and emits up to 50,688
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

## Data movement and compiler observations for the original mapping

These are counts from enumeration of the scheduler and compiler output.
They do not measure HBM traffic, utilization or speed. The table counts
source payload before multicast, per grid per layer at N=8. W sends
carry 32 KiB each. The two X columns give totals in KiB.

| Mapping | W sends | X for each of L1–3 | X for L4 |
|---|---:|---:|---:|
| Promoted t5 | 270,336 | 3,342,336 | 3,342,336 |
| Separate row ranges | 241,800 | 3,188,736 | 3,265,536 |
| Four fixed-column strips, 112 + 20 | 237,704 | 3,299,328 | 3,320,832 |
| Same strips, 112 + 8 + 12 | 237,704 | 2,709,504 | 2,731,008 |
| Same strips, 128 + 4 | 237,704 | 1,923,072 | 1,944,576 |

The fixed columns save 32,632 W sends (12.07%) compared with t5. This is
1,019.75 MiB of source payload and 2,039.5 MiB of shared writes per
layer. At 112 + 20, relative to the separate rows, they trade 128 MiB
less W payload for 108 MiB more X on L1–3 and 54 MiB more X on L4.
A synchronized iteration visits five distinct strips, including the
tail, versus six with the separate row ranges. This count assumes no
skew between CTAs.

| Variant | Side L1–3 / L4 | Main N=4 L1–3 / L4 | Main N=8 L1–3 / L4 |
|---|---:|---:|---:|
| t5 registers per thread | 156 / 154 | 158 / 155 | 158 / 154 |
| Separate rows | 158 / 154 | 164 / 159 | 166 / 159 |
| Fixed columns before tuning | 157 / 155 | 160 / 157 | 160 / 159 |
| With variable launch sizes | 159 / 157 | 154 / 156 | 160 / 159 |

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

The original cubin builds used the default options, the separate
rows (`-DTPOW_FIXED_COLUMNS=0`), and the portable direct-launch path
(`-DTPOW_FORCE_PORTABLE_CLUSTER=1 -DTPOW_GRID_GRAPHS=0`). All 15
device kernels in each build showed zero stack and zero spills.
Use `-DTPOW_TUNE_SPLIT=0` to keep the 112 + 20 fixed-column launch.
Use the [exhaustive host checker](band-checks.md) to reproduce schedule
counts and exercise both portable and nonportable launch shapes. All
12 combinations passed. The Rust vector check and the eight-unit
host test passed. The setup and full run of both control and candidate
stopped at the missing NVIDIA driver. **Verdict is inconclusive on
hardware.** A paired H100 NVL run must check conformance, trial audits,
power, frequency, spread and the lag between launches.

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
* For a second seed, the same CPU model used each sample's actual
  row and warp within the grid. It matched Rust `Model::unit_digests`
  on both ends and 1,024 random interior samples of a 4,194,304-unit
  range crossing `2^40`. It covered all four main strip positions, all
  12 warp positions and 28 tail samples. The test used the logical
  assignment of 112 + 20. The wider layouts preserve these assignments
  as checked separately above. SHA-256 of both text streams was
  `b4a52b0cf77d14355176e1bb74ab677164bed2217d22c7e86613131e95bafc51`.
  These public test inputs can be regenerated with Python.

  ```python
  import hashlib, random
  seed = hashlib.sha256(b"tpow fixed column sampling, 2026-12-17").digest()
  first = (1 << 40) - 104729
  last = first + (1 << 22) - 1
  units = [first] + sorted(random.Random(1376256).sample(range(first + 1, last), 1024)) + [last]
  ```

* The embedding kernel in the shared tree now elects one lane of the
  first warp to issue TMA copies. On the host, enumerating all 32
  possible issuer positions always gave one sender. A check of the
  actual address expressions for launches of 132, 114 and 128 CTAs
  found exactly 2,112 input tile loads and 51,904,512 distinct aligned
  output vectors in each case. Each 16-byte vector was written once
  in the layout expected by the next layer. The rebuilt embedding
  kernel used 156 registers with zero spills.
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
* All 41 library tests passed with `cargo test --release --offline --locked --lib`.
  The CPU-only `tpow-tiny` harness also passed 64 conformance units
  and 1,032 audits. This separate infrastructure check used the Rust
  reference executable, with the development sandbox disabled because
  nested bubblewrap failed. It exercises no GPU code. The command was
  `TPOW_UNSAFE_NO_SANDBOX=1 ./target/release/tpow-bench --leaderboard leaderboards/dev-cpu.json --solver "$PWD/target/release/tpow-cpu-solver" --out-dir "$TMPDIR/dev-cpu-local" --note 'CPU reference harness check only'`.
* Removed three legacy head switches that could skip the W5 load while
  leaving its wait in place. All 15 default kernel text sections stayed
  byte-identical across the change. The final build still stopped at
  the GPU query. The [submit dry run](submission.md) stopped at DNS
  resolution for the Yukon API, before any upload.

## Fitting multicast to the available SMs

**Hypothesis before testing.** The 20 side blocks currently transfer
48 KiB of X per stage each. For eight of those blocks the same output
mapping could instead use a single 2 × 4 cluster with 12 KiB per block.
Over 128 tiles this would save 576 MiB of source payload per layer.
If the GPU can fit an eighth 2 × 8 cluster it could cover 16 of those
blocks directly, saving 1,344 MiB. The target is a 1% reduction in
batch time. If the blocks cannot run together, an extra wave could
erase all the savings. The CUDA [occupancy API](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__OCCUPANCY.html)
provides an upper bound. The proposed test compares both the digests
and elapsed time on the same dummy model in untimed initialization.
The two-launch schedule remains the control.

The earlier u1 test in [campaign.md](campaign.md) fit an additional
cluster but gained no speed with a third stream. The new mapping keeps
the same columns for 128 iterations and shares the fourth strip between
launches. This changes both the source traffic and the penalty of a lagging
side grid. Placement alone cannot justify enabling the third stream.

The prototype uses the existing 2 × 4 kernel for one extra cluster
when the occupancy estimate is at least 15 eight-block clusters for
both kernels. The main launch uses seven 16-block clusters. It gets
first priority for placement, then the extra cluster, then the six
two-block clusters. If instead both kernels support eight 16-block
clusters, the main launch takes all 128 fixed columns directly. A
launch-completion event is only a scheduling hint. Each secondary
stream also waits on `input_ready`. The main stream explicitly waits
for the completion of every secondary stream before consuming outputs.

The new configuration is warmed once and timed in four pairs in
alternating order. Each run compares all 50,688 dummy digests to the
initial warm-up, before receiving any trial input. A mismatch on the
new path, any trial taking over 125% of the control time, fewer than
three wins or a total time of at least 99% of the control all leave
the original 112 + 20 grouping selected. This test is performed once
in `tpow_init`, before graph capture. The portable 2 × 4 main path
keeps the original grouping. On development runs the diagnostic line
reports the candidate, number of pairs, summed times and selection.

The host scheduler check covered both new splits. A second temporary
C++ check ran the extracted host launcher and selector with simulated
CUDA calls, stream dependencies, capacities, digests and timings. It
verified 32 direct sequences and 90 selection scenarios, including a
capacity lower for the head, unavailable occupancy data, a late digest
mismatch and a second wave. In total 15,632 kernel launches were
modeled. **Hardware verdict remains inconclusive.** No device timing
or layout selection has been observed here.

## Cost of exchanging the side operands

A concurrent revision introduced a 1 × 2 side cluster. It sends a
24 KiB activation multicast and two 32 KiB unicast weight panels per
stage when nothing is retained. The earlier 2 × 1 side cluster sent
48 KiB of activations and one 32 KiB weight multicast. Weight reuse
and the activation cache policy both affect this trade. The number of
weight sends previously quoted for the original schedule applies only
to that schedule.

A host enumeration of the new 112 + 20 path counts 272,736 weight
sends and 2,358,720 KiB of X per regular layer. The last four CTAs now
walk 32 row tiles with a single column before turning. The working
hypothesis is that the same long vertical traversal with two rows
per cluster could save source bytes and energy by returning to weight
multicast on the side. The measurement target is over 1% in elapsed
time on identical complete batches, with every digest matching.

### Comparing multicast on a vertical tail

The default side clusters each supply X to two adjacent columns. A
second specialization supplies W to two row halves for one column.
For the last four CTAs, both specializations visit the last 32 row
tiles and all 16 columns. X sharing covers four columns at a time for
32 steps. W sharing covers two at a time for 16 steps. At each turn
the row is unchanged. The ordinary epilogue keeps both X stages, and
the head keeps just the first. Initial bias loads fill two banks. A
bank is refreshed at K step 2 of its next epoch, at least 16 full
iterations after its previous use. A barrier per tail epilogue is no
longer needed.

These are enumerated source payloads for a 12,672-unit grid. Each W
send is 32 KiB. The last column adds X and W only, before multicast.
Bias, final projection and output traffic are excluded. The values
are independent of any estimates of cache hits or power.

| Blocks | Side | W sends | X KiB, L1–3 / L4 | X + W MiB, L1–3 / L4 |
|---|---|---:|---:|---:|
| 112 + 20 | X | 272,736 | 2,358,720 / 2,359,008 | 10,826.44 / 10,826.72 |
| 112 + 20 | W | 236,864 | 3,339,648 / 3,340,992 | 10,663.38 / 10,664.69 |
| 112 + 8 + 12 | X | 258,384 | 2,162,112 / 2,162,400 | 10,185.94 / 10,186.22 |
| 112 + 8 + 12 | W | 236,864 | 2,749,824 / 2,751,168 | 10,087.38 / 10,088.69 |
| 128 + 4 | X | 244,032 | 1,768,896 / 1,769,184 | 9,353.44 / 9,353.72 |
| 128 + 4 | W | 236,864 | 1,963,392 / 1,964,736 | 9,319.38 / 9,320.69 |

At 112 + 20, W multicast saves 163.06 MiB per regular layer and
162.03 MiB at the head at the cost of 16 extra 1 KiB bias refreshes.
X multicast needs fewer activation loads. Those loads can be more
expensive than weights in L2, so the byte count cannot predict a winner.

The selector first compares a feasible wider grouping with 112 + 20
using X multicast. Holding the selected grouping fixed, it compares
W with X using the same four-pair test. The additional warm-up and all
comparisons run before CUDA graph capture in `tpow_init`. Turning off
split tuning or using portable clusters keeps the X control.

**Verification on CPU-only Linux, CUDA 12.8.93.** The default build
now contains 16 kernels with zero stack and zero spills. The side
register counts for L1–3 / L4 are 160 / 154 for X, 160 / 157 for W.
The main counts are 160 / 159 for 2 × 8 and 154 / 156 for 2 × 4.
The [host checker](band-checks.md) passed 24 cases. A temporary C++
harness using the actual launch and selection logic with simulated
CUDA calls passed 32 direct paths and 855 selector cases, including
unequal capacities, late mismatches and slow timings. It simulated
9,057 batches and 324,656 kernel launches. The extracted batch loop
passed the 199,702 boundary and event-order cases again with the new
model event. The KAT and eight-unit host test passed. The two
configured H100 commands stopped at the missing GPU query and the
submission dry run could not resolve the service. **Verdict remains
inconclusive on hardware.** No GPU performance, power, clocks or
host utilization measurements are available for this revision.

The [copy check](transfer-checks.md) on the same revision passed
6,488,064 block stages. It substitutes address tags for the data in
each actual bulk copy and expands multicast masks into destinations.
The two schedules had 14,814,168 source operations and 58,496,224
deliveries in total, including the 384 bias refreshes. Four deliberately
broken variants of the host test each failed on the intended mismatch.
These changed the 1 × 2 mask from 3 to 1, the 2 × 1 X pitch from 384 to
192, the W panel selector from r to r XOR 1, or omitted the bias credit.
An initial test assumed all destinations needed 128-byte alignment.
The plain 1D bias copy allows 16 bytes, so the checker was corrected
without changing the solver.

In addition to the default cubin, the separate rows, portable direct
launch, disabled tuning (`-DTPOW_TUNE_SPLIT=0`) and alternative embedding
(`-DTPOW_EMBED_V4=0`) each compiled with 16 kernels and no stack or
spills. Both side layouts matched all 512 public digests and all 1,026
samples across `2^40` in CPU emulation. The two output hashes for each
layout equal the reference hashes in [additional host verification](#additional-host-verification).
For both orientations the packed model matched all 67,108,864 weight
bytes and all 16,384 bias words after accounting for the permutations.

## Earlier work used

The direct starting point is t5 (`8710f4e7`) and its parent
`67e14522`. The earlier stationary-weight experiments in `3b431f83`
and `deb14c99` and the X/W traversal in `7e634061` are relevant to
the two-stage reuse decision. The separate-grid comparison has similar
geometry to `f0fbf0c3`. The 256-channel adjacent-bit metric in
`b6bd0068` and the 4,096-row exploration in `633d1343` informed the
ordering comparisons. The earlier fixed-column result `18db5df6` is the
comparison point for the vertical tail. The [submission declarations](submission.md)
describe the individual dependencies.
