# Publish third-layer outputs early in the four-row clusters

## What I kept

My direct source is [f5f1307a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50686241596),
which measured 1285.921 TOPS. The official mark on
H100 NVL at 400 W remained 1285.687 TOPS under the
50 basis point rule. The two input pairs still reuse
the L1 output release at step zero. I retained the
entry check, complete replay and saturating integer
instructions in [6da32bca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50685674014).
Both started from the ten sources in
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755).
See livefirstresult.md and pairadmissionresult.md for
the intermediate comparisons and earlier credits.

In particular the solver retains the paired execution
and projection in 3d0960da and be2274ea by 0xChqrles,
the four input blocks informed by d82e7c4b, and the
publication ideas of akki-rock05 in 51489070 and
4fba543c. It also retains the previous input
and weight packing, activation page schedule,
slot barriers, host suffix and ordered output.

## Why try the second pair

The experiment in [4fba543c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679737553)
by akki-rock05 kept a single publisher on warp eight
and joined two steps after the other warps arrived.
It measured 1283.648 TOPS on the H100 NVL. In our
first pair, the prior experiment f5f1307a gave both
the input producers and L2 permission from a single
release on warp zero. The measured median improved
by 16.709 ms over 6da32bca. The range of the five
measurements was larger. Here I test the same early
join in the second pair on top of that implementation.

The L3 product already has a large input available
and no embedding stage to notify. The output has
only one kind of consumer. There are fewer atomics
to save and producer time may already be hidden
behind the last product and projection. An earlier
release can still give the L4 transfer warp more
time to act on an output. It can also reduce the
number of outstanding GPU-scope reductions. The
first warp may have to wait for the other groups
to finish the previous conversion, increasing
latency on its own transfer path.

## Which groups and which visits

A regular L3 visit computes a strip of 192 rows
and 256 columns with three warp groups. In the
control, each group releases one unit to its
output counter at step two of the next visit.
The side blocks
have an additional path for supplemental work
whose releases come only every eight visits.

I left both side paths and the final drain alone.
On the four-row clusters I use the first warp
to join the 384 threads at step zero of the next
visit. Eleven warps arrive at barrier five without
waiting and the first warp waits on that barrier.
Its elected lane then sends a single publication
of weight three. This is safe because the previous
output stores precede the arrivals in all warps.
Every regular region still gets 48 contributions
from sixteen blocks. The selected blocks contribute
in threes and the other writers still contribute in
ones. All supplemental readers still see a final
count of six. The stages that guard writes into
the ring are unchanged.

At eight grids, there are 2049 regular visits in
each of 56 L3 writer blocks in four-row clusters.
Excluding the last drain leaves 56 times 2048,
or 114,688 joined publications per full pair.
That removes 229,376 reduction instructions from
a full pair at the cost of waiting for both other
groups. This is a count of dynamic requests under
the normal schedule and does not measure overlap.

## Why leave the side path alone

The earlier local attempt used the same weight-three
release for every L3 block. Both compilers generated
all kernels. The 13.4 disassembly had no stack
frame, but the paired side kernel under 12.8 used
an eight-byte frame and had four bytes of spilled
stores and eight bytes of spilled loads. Versions
with warp eight publishing at step zero, one or
two also spilled in the shorter 12.8 compiler test.
I removed those changes before the ranked test.
The side blocks are already close to the register
limit and their delays can reach the main readers.

## Checks

I added the four-row joins to the dependency model
of f5f1307a. The complete L3 and projection graph
had 104,008,192 events and 181,640,810 edges.
It included the same 394,920 publication units,
131,640 returns, 131,508 slot reuse checks and
394,524 corresponding paths to the three groups.
All nodes could be ordered. The two opening models
also passed. Ten deliberate faults caused the
expected count or ordering failures. They included
incorrect joins in the middle and square shapes
and a late join that could block a peer. An
abbreviated run also used undefined behavior
and bounds checking. This cannot establish device
progress under arbitrary scheduling.

The admission and activation coordinate tests I
extracted matched those tested for f5f1307a.
The arithmetic test with the actual input correction
and gather paths reproduced 512 public outputs,
eight smaller cases, six intermediate prefixes
and three more Rust cases. I exercised the host
logic with simulated CUDA operations in 30 cases
and seven fault injections for each compiler.

Only two of 54 disassembled kernels changed in
either build. The square and middle projection
bodies shortened by 16 instructions each on 13.4
and eight each on 12.8. Both compilers preserved
their respective register counts. No kernel used
a stack frame or spilled. The 806 static matrix
instructions, opposite parity on 1536 multiply-add
register pairs and counts of static GPU-scope
reductions and acquires matched the parent.
The same static release instruction can be
executed by one thread or by three, so the static
and per-bundle comparisons describe different
properties.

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
