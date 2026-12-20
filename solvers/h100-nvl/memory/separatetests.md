# Separate row and column release in a two-row cluster

## Hypothesis, 2026-12-20 UTC

In the two-row, eight-column cluster each block contributes
one piece of X to its row and one piece of W to its column.
For a single receiver, the incoming row of X publishers
collectively depends on both rows. Each of the eight
publishers had to wait for the other reader in its own
column. Both W publishers depend on all sixteen locations
for the same reason. Test letting each side wait on just its
own readers. This is most useful if a lagging reader is
delaying an otherwise available long copy. It can cost more
than it saves when the two issuers compete for instructions
or reach the same bottleneck.

s1971 is the concurrent input pipeline described in
[orderstreams.md](orderstreams.md), including the register
staging of W5 from [78c996c2](heldweightsresult.md).
It keeps ordinary integer resets. Only full two-row
products use the new path.

## Static screens

All screens used CUTLASS 3.9.2, sm_90a and the same two
main kernel instantiations unless specified below. Loop
lengths are instruction addresses in the repeated four-stage
region including branches. They do not measure execution
cycles. The build host has GCC 13.3 and no CUDA device or
driver. No GPU score, peak fraction, spread, temperatures,
clocks, power or CPU utilization are available locally.

* c2113 through c2144 replaced the named gate with per-warp
  cluster arrivals for the ordinary product. Of 28 distinct
  cases, 24 had no stack issue. Even the shortest loop of
  397 slots had to be considered against four to six full
  memory barriers per body. Reject that design.
* A proposal to rely on payload completion for ordering
  prior unrelated operations was rejected before coding.
  See the [PTX asynchronous operation rules](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-operations).
  Keep explicit return signals and the final cluster barrier.
* d2145 through d2208 separated the two signals and changed
  the two issuing warps. Excluded 16 combinations in which
  the X issuer could wait on its own delayed projection
  release. All 48 screened pairs compiled cleanly with
  13.4.92. d2145 cost 582 and 643 slots on the two paths.
* d2209 through d2272 used one transfer instruction for
  both cases. Each selected warp uses its own base, size,
  wait mask, phase and cache policy. The row warp sets the
  one common receive count, including W on fresh stages.
  46 of 64 passed the 13.4.92 screen. d2210 pays for two
  explicit returns to its own block on fresh steps.
* d2273 through d2276 tested explicit cluster scope for
  remote arrivals and local waits, and a compile-time guard
  on the warp broadcast. The former adds six MEMBAR.ALL.GPU
  and six CGAERRBAR per four-stage loop. Use the same
  mbarrier.arrive.shared::cluster and local try-wait protocol
  as the original and CUTLASS 3.9.2 ClusterBarrier. The
  credit announces local reader retirement. It carries
  no data for a remote generic load. Each warpgroup
  waits for the relevant tensor operations before the local
  named barrier. The ready phases still track the data
  transfers separately. Do not rely on this handoff to
  publish arbitrary additional writes to the cluster.
  The explicit compile-time guard on the shuffle preserves
  the short-case machine code.
* d2277 through d2324 tested replacing a self signal with
  participation at the existing named gate. All 24 odd
  numbered pairs screened on CUDA 13.4.92 passed. Their
  ordinary bodies spanned 458 to 470 slots. Use the
  adjacent issuing warps and a direct XOR map in d2278
  with the compile-time shuffle guard.

| Version | CUDA 12.8 ordinary | Projection | CUDA 13.4 ordinary | Projection |
|---|---:|---:|---:|---:|
| s1971 | 469 | 530 | 452 | 509 |
| d2210 | 475 | 544 | 458 | 523 |
| d2273 | 503 | 572 | 486 | 551 |
| d2278 | 478 | 546 | 461 | 526 |

All four full versions compiled with 31 kernels on both
toolchains. d2210 changed 10 instruction streams. Six of
these were short grids affected by compiler scheduling.
d2278 changes exactly four from s1971 on both versions.
All the input, digest, side and partial kernels matched.
Both d2278 builds allocate 161 registers for ordinary and
166 for projection in the main grid, with zero spill or
stack use. CUDA 12.8.93 inserted extra warpgroup arrivals
in projection, as in the control. The CUDA 13.4.92 build
reported no C751x diagnostics.

## Buffer ownership

Warp zero and warp one both wait for four warps at named
barrier 6 or 7. The first warp of each of the other two
groups arrives after local use. On projection step 15,
the two notifications wait for the reductions to finish
reading their slabs and overlap the next tile's step zero.
Both of those issuers belong to group zero. The initial
gate still precedes every multicast. The existing final
cluster barrier covers the last accesses.

In a cluster of width N, lanes 0 through N−2 in warp zero
return X by flipping the column bits of the local rank
with 1 through N−1. Lane N−1 flips just the row bit to
return W to its partner. Count N−1 and 1 respectively.
A local publisher leaves this gate only after the readers
release, so there is no need to send either signal to itself.
Two 64-bit words at offsets 8 and 16 in the existing 32-byte
projection barrier area hold the W returns. The first
eight bytes remain dedicated to the projection.

The X warp waits before every replacement after the first
two stages. W stays in place for the first two stages of
every later turn, so steps 14 and 15 send no W returns.
For global stage g the X return parity is the low bit
of (g >> 1) XOR 1. The W parity also XORs g >> 4 because
it advances seven times per slot per turn. Consume each
live phase before sending the same operand for a later
use. An ordinary main grid sends 1,605,632 X and 200,704
W returns. That is 1,806,336 total versus 2,064,384 in
s1971 and 2,236,416 in d2210. For the 120 blocks of the
portable plus middle layout the ordinary counts are
952,320 versus 1,228,800. The last projection step omits
an X return per peer, since there is no next iteration.
Multicast bytes and dense arithmetic are unchanged.

The 8 KiB W5 staging and three 8 KiB reduction spans were
checked at 16-byte granularity. All are in retired odd-slot
X storage, disjoint from both live W ranges and each other.
The W5 writer follows retirement of the first K128 panel
in group two. No other group reads those 8 KiB.

## Independent checks

The replay extracted the address mapping, predicates, masks,
producer selection, counts and parity expressions from
the worker. It checked the ordinary and projection schedule
at both widths, including the portable main and middle
grids. All 44 cluster cases covered 2,048 stages per block.
The validator initially assumed the generic bias transfer
on step two. In the full path it belongs to the initial
request. The corrected comparison removes the generic
bias and adds the actual initial count. The first
implementation rejected all eight injected errors. The
uniform and implicit local-return versions each rejected
nine, including an incorrect source offset.

The independent graph checks the local joins including
the issuers, delayed odd-slot reductions, all remote
copies, retirement before reuse, and both combinations
of widths. It includes local reuse dependencies even
when a local signal is elided. There are 891,344 transfer
requests and 3,646,784 reuse edges per product across
the 232 blocks of both alternatives. Projection has
10,868,736 vertices and 22,410,192 total edges. Ordinary
has 10,452,992 and 21,699,576. Both sorted without a
cycle. Four adversarial choices of issuer give the
expected cycles. In particular group one cannot own the
X wait for the incoming odd slot while deferring the
old odd release to the next step zero. Group two cannot
be responsible for a refill it must wait for before
committing the next odd fragment.

A separate sensitivity check varied the X transfer duration,
rare late copies and release skew, with a single local
tensor resource and three requests of 1,024 ticks each per
stage. It checked 96 parameter sets across both widths
and both epilogues with ten matched pseudo-random traces
each. The return-mask unions fell from 16 to 9 at width
8 and from 8 to 5 at width 4, with just N on a W reuse.
Late transfers could benefit, while several cases with
regular service showed zero gain. Modest extra issue cost
could erase the improvement. The model omits real cache
and interconnect contention. No modeled timing is a score.

The stream check covered 811,008 schedules over 2,433,024
bundles and rejected ten negative controls in each worker.
The arithmetic replay for d2210 and d2278 passed eight public cases,
six intermediate prefixes, three further Rust comparisons
and all 512 public outputs in both cases. Both repository host tests passed
eight units for each worker. The staging build matched all
31 kernels of its development build. These checks cannot
establish device liveness.

## Commands

The development checks used scratch copies outside the
ranked tree. The names below refer to those local checks.
Full builds used the track script with CUDA 12.8.93 and
the local CUDA 13.4.92 toolkit with the same sm_90a target.

```bash
bash hbprobe.sh d2277 13
python3 cscan.py single/d{2277..2324..2}-13
python3 dverify3.py d2278
g++ -Id2278 -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all d2278verify.cpp -o d2278verify
./d2278verify
g++ -Id2278 -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all dgraph.cpp -o dag2278
./dag2278
g++ -Id2210 -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all dtestmodel.cpp -o dtestmodel
./dtestmodel >dtestmodel.out
python3 readdtest.py
bash dmath2210.sh d2210
bash dmath2210.sh d2278
./d2278stream
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/d2278" sm_90a "$v/v12/d2278-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/d2278-art/build.sh" rf129
python3 "$kit/diagnostic/compare_sass.py" v13/s1971-art/asm v13/d2278-art/asm
```
