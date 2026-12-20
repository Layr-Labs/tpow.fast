# Computing the embedding inside the first hidden product

## 2026-12-20 UTC

Development host with six Broadwell virtual CPUs, CUDA
12.8.93 and 13.4.92, CUTLASS 3.9.2, no GPU. The reference
for these changes is [w1036](registertile.md). No H100
result, driver measurement, throughput, peak percentage,
spread, power, clock, temperature or CPU use is available
for the new kernels. The scored reference underlying this
series is [84da8b30](embeddinghalves.md). The earlier
[56 plus 56 worker](bandsresult.md) combined two large
4096-term products. It lost throughput. This experiment
combines a 64-term projection with one large product.

## Why test it

On each full grid the first 896 of 1,056 tile rows occupy
672 MiB after the embedding. Keep 10.5 MiB of the original
64-byte rows in the first part of the same page. This avoids
writing the 672 MiB to global memory and reading it back
as an input to the next kernel. Each of the 16 ranks reads
its own copy of the short rows. Three 64-row groups use
the same A and B descriptor format for the small product as
in the normal input layer. Every rank keeps 256 channels of
64 weights and bias in shared memory. The following three
4096-term products use the original worker.

A 16-block cluster covers one whole 192-row strip and all
4,096 output channels. At each step each rank makes eight
channels of a 128-channel input panel from two 32-term
instructions. It then uses all 128 channels to update
256 output columns. The 16 producers use disjoint addresses.
Each group writes 512 bytes locally, with pairs of lanes
forming aligned eight-byte words for 15 remote destinations.
The distribution uses 8 asynchronous store instructions
per lane with the local rank predicated out. It costs
23,040 remote bytes per SM per step, or 15 bytes per SM
cycle if done in the 1,536 ideal cycles of the large
multiplication. [An H100 distributed shared memory test](https://seanzw.github.io/posts/gpu_dsm_bw/)
uses different transfer instructions and routing. Its ring
measurements provide a reason to check this cost on device.
The full W1 panel also costs 32 KiB per block on a refill.
W1 has no multicast in this design.

## Dispatch and ownership

- The optimized path needs support for the nonportable
  16-block cluster and occupancy of at least seven clusters.
  The original path handles an unsupported configuration
  and all incomplete grids. The new path uses the same
  private model and 64-bit absolute first index throughout.
- Each full grid starts with 112 directly computing blocks.
  A concurrent launch of 20 blocks in ten pairs handles the
  remaining 160 tile rows with the standard embedding.
  The first 16 cover 128 tile rows with fixed columns.
  The last four cover 32 tile rows with four column phases.
  The original launch completion event orders the two
  launches and the side completion event joins the streams.
- Three shared slots of 57,344 bytes occupy 172,032 bytes.
  W0 occupies 16,384, the two short input buffers occupy
  24,576, biases 2,048 and the eight barriers 64, for
  215,104 dynamic bytes. Initialization and exit both
  synchronize the cluster.
- The ready barrier has three arrivals, one per local
  group, accounting for 7,680 remote bytes apiece. The
  first also accounts for W1 on a refill. Each group
  fences its local writes for the async proxy and meets
  at its 128-thread barrier before announcement. A read
  waits at cluster scope. The empty barrier collects all
  48 groups' releases after the matrix wait. Each producer
  must collect those 48 credits before overwriting a slot.
  A remote store can reach a destination before the
  destination has received its own last empty credit.
  The sender must already have received the equivalent
  clearance from every reader. The transaction count on
  the new ready phase is independent of the prior empty
  phase. See the [PTX store](https://docs.nvidia.com/cuda/parallel-thread-execution/#data-movement-and-conversion-instructions-st-async)
  and [barrier rules](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier).
- f1530 projects panel g while consuming g−1, starts W1
  for g+1 before publishing g, then drains at each tile.
  f1611 starts the first two projections only once.
  It consumes g−2, issues W1 for g, publishes g and
  gives back g−2. Two projections of the following row
  overlap the last two large products of the current
  row. The final row ends with two receives and a drain.
- f1611 chooses physical panel (g−3 floor(g/32)) mod 32.
  All 32 appear exactly once per tile. The first three
  after a row turn reuse the last three W1 panels in
  the same shared slots. This saves 381 refills per
  main block, 42,672 or 1,398,276,096 requested bytes per
  full grid relative to f1530. It still needs more W1
  traffic than the original two-row multicast. These
  are request counts. The change in physical memory traffic
  and device time requires a device experiment.

## Compiler screens

The scratch builds used the ranked optimization and
architecture with the two CUTLASS include directories.
Counts below refer to CUDA 13.4.92 unless stated.

| Range | Finding |
|---|---|
| f1341 | A fourth dedicated group needs 154 registers against a limit of 128. C7602. |
| f1342 to f1377 | Splitting the N dimension and moving the register limit between groups still caused C7512 and spills on all 36. |
| f1378 to f1413 | Three shared groups fit. A branch for the opening panel caused C7518 on 24 of 36. |
| f1414 to f1449 | A separate first panel removed both problems on all 36. |
| f1450 to f1497 | Issuing W1 ahead cleared the screen on all 48. Three of seven 12.8 retests had C7520. |
| f1498 to f1529 | Pairs of lanes send eight-byte messages. All 32 cleared the screen. One of four 12.8 retests had C7520. |
| f1531 to f1562 | A lead of two panels fit without spills on 20 of 32. |
| f1563 to f1610 | Weight retention and carrying two panels into the following tile fit without spills on 24 of 48. |

Both complete builds have 32 GPU functions. The new opening
uses 161 registers in f1530 and 168 in f1611, with no stack
or local memory in either build. The shortest steady backward
loop with both matrix shapes and the remote sends has 231
instruction slots for f1530 on both toolkits. It has 195 on
12.8 and 194 on 13.4 for f1611. Both issue two small and
four large matrix instructions, with two drains in the
loop. Only 2 of the 29 pre-existing functions have different
instruction bodies after normalizing template names. Both
are short 1 by 2 kernels using the revised tile selector.
The 12.8 C7519 remarks concern existing projection functions.

## Validation

Scratch commands used during development, with v, tmp,
kit and TPOW_CUTLASS_DIR pointing to the experiment folder,
build root, offline worker kit and pinned headers.

```bash
python3 f7gen.py
python3 f10gen.py
bash fprobe.sh f1563 13
bash fprobe.sh f1563 12
for version in f1530 f1611
do
  TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/$version" sm_90a "$v/v12/$version-art/solver"
  CUDA134="$tmp/cuda134" "$v/v13/$version-art/build.sh" rf129
done
python3 fsass.py f1530 f1611
python3 fsteady.py v1?/{f1530,f1611}-art/asm
bash fmath.sh f1530
bash flmath.sh f1611
python3 fphasebuild.py f1530
python3 fphase2build.py f1611
python3 ftrace.py f1611
for prog in fphplus fphplus2 ftrace
do
  g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -fno-strict-aliasing -If1611 -fsanitize=undefined,bounds -fno-sanitize-recover=all "$prog.cpp" -o "$prog"
  ./"$prog"
done
```

The 13.4 script uses a separate offline copy of the
source under its fixed local target name rf129. The two
full source trees differ only in inline_input.cuh.
The coverage generators were fcov.py and fcov1611.py for
fcover.cpp, and fsgen.py plus fstreamgen.py for fstream.cpp.
The host checks used UBSan and bounds instrumentation for
the dispatch, layouts, phase model and the small arithmetic
comparisons. The 512-output comparisons used optimized
host builds.

- Both workers matched eight public digests, six activation
  prefixes, three extra Rust cases and all 512 public outputs.
  Each simulated 192-row tile checks the short input swizzle
  and packed W0, all 16 destinations, remote byte totals,
  per-word ownership and the resulting activation bytes.
- Both covered 16,896 opening tiles, 40,960 tail stage
  transfers, 5,505,024 short input vectors and 202,752
  launch patterns. The ordinary and projected checks
  covered 69,697,536 requests and all 16,777,216 weight
  byte offsets. Three deliberate errors failed per build.
- The extracted dispatch covered 811,008 schedules over
  all 101,376 lengths, including direct launches and graphs,
  model preparation, optimized and fallback paths. Three
  omitted dependencies failed per build.
- The f1611 control-flow replay executed 1,376,256 pairs of
  group operations, 43,008 group epilogues, 14,336 input
  loads and 416,080 W1 refills. Seven damaged variants failed.
- Each dependency graph ran 74 schedules from 1 to 128
  tiles, with 43,189,888 events and 27,740,160 remote group
  deliveries per version. f1530 passed 115,191,936 edges and
  nine negative controls. f1611 passed 113,562,976 edges and
  eleven negative controls. The original f1530 checker omitted
  the wait before issuing the final panel. The first f1611
  checker reset both barriers on a single event. Separating
  them exposed 1,317,960 deliveries before local empty
  notification in f1611. All prior readers had retired in
  every such case. Both corrections were in the checker.

**Verdict** Keep f1611 as an unmeasured candidate. Its
larger register footprint and the distributed stores
could erase the saving from the shorter data path.
Leave the current submitted implementation intact.
