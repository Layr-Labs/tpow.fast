# Preparing half the first activation during its consumer, 2026-12-20 UTC

The reference here is [f135229d](slottedweightsresult.md) at
1,261.065 TOPS. The new input path changes only the first
two products of a full bundle after the first. Its aim is
to save time writing and rereading half the embedded bytes
from HBM under the board power limit. The earlier buffered
opening in 309ce9e3 assigned eight blocks to producing rows.
Here the workers operate on four tile rows per step. Four
producers leave 128 dense blocks, exactly 132 visits each.
Interleaving the two products costs extra visits for the
first hidden layer, synchronization and seven additional
prefix launches per bundle. The effect on the board is open.
The 3,145,728 bytes per band are a layout fact. No reduction
in HBM traffic has been measured locally.

## Work partition

Each of the eight 202,752-row pages has a prepared
101,376-row prefix and two rotating bands of 768 rows. The
counters use the last 4 KiB. No additional device memory is
allocated. The prefix uses the established four-stage input
kernel with an adjusted source base for each page. The
other half is generated in two pairs of blocks. Each pair
makes a 384-row strip per turn in three steps of 128 rows.
The two blocks cache complementary halves of W0, exchange their
32-byte inputs at the original offsets, and publish one
completion per product warpgroup after the third step.

The first four logical clusters consume the rotating bands.
Two more consume prefix columns 0 through 7. Twelve readers
and four producers share the final cluster. Three readers
per column partition 64 KiB of weights into 21,760, 21,760
and 22,016 bytes. These twelve blocks handle columns 8
through 11 of prefix tile rows 0 through 2. The eight middle
blocks take columns 12 and 13. The side group handles 14
and 15, with four blocks left for tile row 3, columns 8
through 11. All indices restart each turn. The two
independent launches only read the prepared prefix. No
cooperative member waits for either launch.

Publication uses eight GPU-scope additions with acquire
and release semantics. Each rotating reader acquires all
eight and fences the asynchronous proxy before issuing the
first transfer. Each block in turn returns a credit after
its last shared-memory arrival. It has finished reading
global input even if other groups are still operating on
the shared copies. Before reusing a band each writer waits
for all 64 credits and synchronizes its 128 threads.
The next first transfer can be issued before the previous
final transfer retires. One band would allow a waiting
cycle. Every counter has one generation per page and is
cleared at launch. The two other slot protocols stay
local to a cluster.

## Development checks

A CPU-only workstation with GCC 13.3 built the sm_90a code
using CUTLASS 3.9.2, CUDA 12.8.93 and CUDA 13.4.92. No
device, driver, GPU profile, speed, peak ratio, clock,
temperature, power, spread or CPU measurement is available
here. The two compilers each retained all 34 original
kernel bodies byte for byte. The new main, middle and side
entries used 168, 162 and 161 registers. No entry used
local stack or spilled. CUDA 12.8 emitted six C7519 notices
as for the parent. They are absent in the 13.4 log. The
main specialization has 20 static integer matrix instructions
in the disassembly, with 16 in each additional specialization.
Both builds retain two strong GPU atomic additions, the GPU
fences and cache invalidation operations in the main kernel.
The staged build matched all 37 entries of the research
build on CUDA 12.8.

The original 24 isolated CUDA 13.4 trials varied loop
unrolling, the point of credit return, request timing
and the variable weight extent. Every one spilled, with
52, 60 or 88 bytes stored and as many loaded. The next
24 trials tested six methods of describing the layout,
two choices of descriptor handling and two bias schedules.
Keeping two compact descriptor bases eliminated spills in
12 cases. I chose the direct arithmetic layout and kept
the original bias ordering. These comparisons concern
compilation only.

I compiled the layout and the extracted expressions as
C++17 with GCC using bounds and undefined behavior checks.
The ordered list below records what was tested and where
the models have limits.

1. All 35 cluster placements covered 591,360 output tiles,
   once per required position. For three placements a
   256-byte occupancy map also covered 1,521,408 transfer
   requests, 5,119,488 arrival targets and 810,240 slot
   checks. Both retained W steps were checked across turns.
   Two original test mutations removed weight work that
   was already absent. Moving those mutations to a fresh
   step made all eleven controls observable.
2. The producer test used the actual row, column, swizzle
   and descriptor expressions. All eight pages gave
   1,622,016 block reads and 207,618,048 output vectors.
   I compared their positions to an unbuffered embedding.
   The paired input uses two separate 64 by 64 planes per
   128 rows. The reference accounts for both the 4 KiB
   group stride and two input blocks per row. The dense
   address check covered 184,320 descriptor pairs. All six
   mutated cases failed. The embedding arithmetic and input
   generation matched the parent text after adjusting
   names and the peer mappings.
3. Two graphs each checked 1,229,448 vertices and
   3,851,892 edges. One accounts for next issue before
   the current wait, the other only requires that issue
   before completion of the local three-group gate. The
   elected warp must take part in that gate. These models
   checked both directions of the rotating protocol, the
   four producer slots, and reader acknowledgments. The
   second model allows the retirement lane to run before
   the elected lane issues a request. The first progress
   test omitted the next-issue dependency and missed a
   single-band deadlock. A missing reader can also be
   masked by a causally later neighbor. After accounting
   for the issue and testing the loss of a cluster's
   returns, the test detected all six changes. Graphs
   cannot establish actual GPU scheduling or visibility.
4. The stream simulator checked all 101,376 legal bundle
   sizes across 24 settings, including the first bundle,
   graph replay, fallback and tails. It covered 6,488,128
   rotating pages and detected 16 mutations. Its printed
   count of 12,976,184 counts input launches, including
   the split prefixes. There were 2,433,024 schedules.
5. The independent CPU arithmetic replay matched the
   512 public outputs, eight smaller cases, six prefixes
   and three Rust comparisons. This does not execute the
   GPU protocol. Both repository host tests passed eight
   cases. The official workload is needed to assess
   correctness under concurrency and performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
# Development harnesses from the local research directory
bash h36cover.sh h3664
bash h36embed.sh h3664
bash h36graph.sh h3664
bash h36stream.sh h3664
bash gmath.sh h3664
```

Verdict is inconclusive pending the remote timing. The
[previous worker](slottedweightsresult.md) stays available
separately. No changes were made to the protocol, output
order, exact arithmetic or handling of private inputs.
