# Acquire both live input strips in parallel before reusing the 384 rows

## Where a second barrier can be saved

My [97acbbd6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50699876557)
measured 1291.655 TOPS on the H100 NVL and passed
7182 audits. The median was 7.014236117 seconds,
2.497 ms short of promotion. It used the early
individual publication of L1 results and separate
input credits. This is my direct control. Its
input producers also complete the previous output
while the main workers run the opening pair.

The four producers run in two clusters of two.
Each cluster writes half of a 768-row page. It
generates 384 rows in three 128-row steps. The
readers release the same region in two 192-row
strips. The middle write contains 64 rows from
the first strip and 64 from the second. The
control waits for the first old strip before
step zero and the second old strip before step
one. Each wait uses a single elected thread and
a barrier among the 256 threads making the stores.

The previous two strips are both needed by the
time we reach that middle write. I start both
waits before step zero. Thread zero reads the
first count and thread 128 reads the second.
These threads belong to different warps. Each
uses an independent aligned 32-bit acquire and
the retry delay from dadon's fa7fc20d. Both
requests are immediate on the first attempt.
Each warp can wait on its own 16 contributions.
Then the existing named barrier joins the two
128-thread groups before any of the stores.
This removes a second 256-thread synchronization
at the middle step. A cost to test is that the
first write must now wait for both old strips.
The two distinct memory locations and the count
of 16 per strip remain unchanged.

## Count and order checks

There are 2112 visits per block and two pages.
Recycling starts at visit two. For each of 2110
reuses a block waits for two counts. That is
4220 waits per block. The number of 256-thread
reuse barriers falls from 4220 to 2110 per
block. The four blocks together save 8440 such
barriers per complete live bundle. The store
completion barriers and the exchange of shared
input buffers within a pair remain unchanged.
Both halves of a strip must finish before L1
can issue the first transfer for that strip.

In particular, when a writer reaches the next
page, it has already finished the stores of the
preceding visit. That visit supplies the next
input which L1 may need before it can return
the two old counts. The extra wait does not
move ahead of publishing that input. Each
producer still waits for the old first strip
before touching it and now also waits for the
second before any write to the reused region.
The writer on step one no longer needs a new
barrier. Steps one and two still publish the
same newly completed 192-row regions.

I extracted both lane choices and addresses from
the candidate into the dependency model. For
each old strip the model checked that both
writer blocks wait before overwriting it.
The full live graph drained 107213568 nodes and
182677768 edges, with 405504 L1 contributions
and 135168 input returns. The non-live opening
and closing graphs each drained 103893504 nodes.
Nine injected errors produced count failures or
cycles. The two new controls omitted one second
waiter or required the return from a generation
whose input was still being constructed.

## Scope of the change

I changed only embed_panel_v4.cuh. The number
of concurrent blocks and memory allocations
are unchanged. The saturating bounded integer
operations, previous-output mapping, activation
layouts and final reductions are identical to
the parent. L1 continues to publish each group
after the first commit in the new visit. Late
admission triggers the same two-slot recovery.
The CPU suffix rule and final partial bundle
are unchanged.

The four input workers and stage return scheme
come from AbdelStark in 71de2f3a and 15ad33b1.
The latter added previous-output completion to
the input workers. The alternating vector refill
and delayed input retry are adapted from dadon's
fa7fc20d through my cba6eb57. The earlier work
in 51489070 and 4fba543c by akki-rock05 informed
the timing of my control publications. The two
paired launches and supplemental work derive from
3d0960da and be2274ea by 0xChqrles.

## Static and CPU checks

Against 97acbbd6 just one of 54 disassembled
kernel bodies changed on either toolkit. The
side input worker retained its 8080 instructions
on CUDA 13.4.92 and 8560 on CUDA 12.8.93. Both
builds went from 161 to 163 registers with no
stack or local allocation. I checked all 806
static integer matrix operations for saturation
and the 1564 mix instructions for opposite
source parity. The routing check covered all
5040 cluster assignments. The refill check
accounted for all 128 starting positions. I
checked 101376 previous output positions and
73101 entry cases. The CPU arithmetic checks
matched 512 small outputs, eight standard
digests, six activation prefixes and three
further Rust digests. The two host objects each
passed 114 simulations and identified eleven
injected faults. The suffix tests covered 15
scenarios with 26 CPU progress patterns and
14 sizes. The tests model intended ordering.
Only device execution establishes performance
and the actual behavior of the transfers.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 54 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
