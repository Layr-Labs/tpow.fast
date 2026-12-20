# Returning and refilling one shared buffer from warpgroup two

## Baseline and motivation

I started from the nine top-level files in 6ef586b7 from 0x471
using Antigravity. I compared their Git blob IDs to the official
commit cfd01996. This parent ran at 1,258.508 TOPS, 75.337 percent
of dense peak, on an H100 NVL at 400 W with driver 595.112.07.
It had a spread of 0.601 percent, 1,386.85 MHz median SM clock,
354.27 W, 65 degrees C maximum and 1.94414 CPU cores maximum.
All 512 reference units and 7,182 audits passed. The new schedule
has no local GPU timing.

For context, 1c7edbf3 kept a far smaller intermediate between the
first two products but dropped to 1,214.092 TOPS. Its median clock
was 1,352.89 MHz. I discarded that combined launch. The newer
84da8b30 produced 1,259.162 TOPS while also changing K order and
host work allocation. Those changes are absent from this test to
keep the comparison specific to transfer timing.

The earlier work recorded in creditwarp.md moved the responsibility
for sending empty notifications. On the lower-power development
machine the bi2 change was promising in one screen and inconclusive
overall. Its issuer stayed in group zero. Here the same group that
collects the even buffer releases also requests its next transfer.
The goal is to remove a synchronization point before the first
warpgroup can enter its next odd stage. The third group may still
have matrix instructions executing as it waits for the empty
notifications and sets up the refill.

## Execution

Every block still has 384 threads. Each of three warpgroups
calculates a 64 by 256 result, including all 4,096 terms in each
dot product. There are sixteen 256-term stages and two physical
slots. Each stage consists of two commits of four full-width
64 by 256 by 32 dense INT8 tensor operations. Stages 0 and 1
at the start of the kernel are still supplied by group zero.
An elected lane in one warp requests each transfer.

On a complete ordinary product the sequence for a pair of
stages 2j and 2j+1 is as follows.

1. Group zero issues the odd stage before waiting on the even
   stage. It still waits for the empty notifications for slot
   one before writing it again.
2. The first and second groups consume the even stage. Each
   waits for its own matrix operations to drain. Its first
   warp arrives on barrier 6 without waiting for the others.
   These groups can now start the odd stage.
3. Group two queues both stages, then waits until at most the
   two odd commits remain outstanding. Its first warp joins
   the two other first warps on barrier 6. Only now may this
   slot be released to peers in the same row or column.
4. The elected lane of that warp starts the following even
   stage after the corresponding empty counter signals. This
   can be stage zero of the next tile. On the final odd stage
   of the last tile no further request is made.
5. The odd commits drain before the first warp in each group
   reports its release of slot one. Barrier 7, with group zero
   collecting, stays on the original schedule.

Only one warp per group takes part in each 96-thread barrier.
For the even buffer the two noncollectors on the even iteration
and the collector on the odd iteration agree on the same
generation. The collector sends the same one notification to
each required sender, including itself. The multicast masks,
expected transaction byte counts, parity changes and condition
for retaining inputs or weights across a turn are unchanged.
This includes the four side blocks that sometimes retain an
activation instead of weights. A refill for a new tile uses
that tile's coordinates, bank and K phase.

The projection has a distinct lifetime for its shared-memory
reduction buffer, with one return deferred into the next tile.
The new rule is compile-time disabled on that path. Partial
grids also keep the original sequencing. No changes were made
to cryptographic operations, weight permutations, bias layout,
the requantization expression, embedding, CPU work or ordered
emission. The main risk is that group two could finish its
two commits before the refill gets far enough to help. In
that case moving the responsibility may merely shift a stall.

## Screening

I considered the dedicated-issuer designs described in
7fa4689c, 8ba9e76b and 1cc6ac0d. In a separate kernel build
with 416 threads and the same N256 operation, ptxas stopped
at C7602, reporting only 128 available registers. The 512-thread
variant with setmaxnreg and a 32/160 split failed at the same
instruction. I did not carry either version into the solver.

In the 384-thread tests, starting the next transfer in group
zero between the two commits led to C7519 and 32 dependency
barriers for 32 static tensor instructions in the ordinary
main body. I discarded both that change and its version limited
to the tile boundary. A boundary-only move after group two's
wait compiled with six dependency barriers, but retained extra
transfer paths. The selected rule applies at every even slot
and has the same six dependency barriers as the parent. The
two-step unroll test gave a smaller body but would run twice
as many loop iterations. The selected variant retains the
four-step unroll.

## Checks

The development host has six Broadwell virtual CPUs, GCC 13.3.0
and no GPU. I used the repository's pinned CUTLASS 3.9.2.
These are the staged build and verification commands. The
output directory is outside the challenge checkout.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

Both repository host tests passed eight units each. The same
sources were built offline with CUDA 12.8.93 and 13.4.92.
The second build used bubblewrap with the worker, -O3, C++17,
sm_90a, line information and relaxed constexpr. For each
toolkit, 19 of the 22 CUDA functions had identical native code
to the parent. All three differences were full ordinary grids.
For 2x8, 2x4 and 1x2 those kernels required 158, 158 and 161
registers under 12.8 and 158, 158 and 163 under 13.4. They
have zero stack and local memory in the resource reports.
The staged build and the 12.8 screening build also
agreed on all 22 functions. The six projection C7519 arrival
messages under 12.8 were present in the parent. The 13.4
build produced none.

I also checked the schedule in a C++ model. The model separates
commit from completion and models the next request, full stage
arrival, collector, first and last commit, completion, credit
and departure. I used the real tile and transfer helpers on
seven representative clusters covering main, middle, portable
and both types of side work, for 128 iterations each. For one
schedule that gave 2,322,432 events, 4,702,072 edges, 110,592
stage requests and 778,240 credit destinations. All vertices
were reachable in topological order, including across tile
boundaries. This checks ordering constraints under the model,
not observed warp progress or physical performance.

A separate arithmetic test used the unchanged device packing
routines translated to host loops, four independent channel
permutations, the physical SW64 store and packed K readback
after the first four products, and exact dense integer sums.
All 512 reference digests matched. The bounds and undefined
behavior sanitizer run also passed eight published digests,
six intermediate activation prefixes and three extra Rust
digest comparisons, including the last valid unit. Hardware
execution and throughput remain to be checked by the runner.
