# Isolate 15 large commit groups in the last hidden layer with immediate projection reductions

## Separating two changes

In [39498f23](https://github.com/Layr-Labs/tpow.fast/actions/runs/50698817172)
dadon combined a change in commit grouping with
a carry of all sixteen projection additions to
the next visit. That measured 1287.547 TOPS
compared with 1291.305 in fa7fc20d. The combined
result leaves open the contribution of the
change in grouping. The two versions have
different register pressure and instruction
lifetimes. I verified the ten public sources of
39498f23 against Git objects at
8996fc40cd841c3c9f44f0b85d6a88ef890bc74e.
I adapted the stage macro and peeled schedule
alone to my [cba6eb57](https://github.com/Layr-Labs/tpow.fast/actions/runs/50699144156),
which measured 1290.589 TOPS. That gives a
direct comparison with the same opening pair,
immediate projection stores and recovery path.
The later opening experiment 97acbbd6 reached
1291.655 with the original grouping. I leave
that change out of this comparison.

## Last two stages

A visit uses 16 stages of two panels. Both
panels have four matrix instructions. In the
control, stages three, seven, eleven and fifteen
had two commits each. The other twelve had one.
Here the first fifteen stages each issue the
eight instructions before committing. I unroll
the first fourteen stages by two in the routed
four by four cluster. The peeled stage fourteen
has the early transfer return. The elected lane
still takes the final transfer completion once.
The last stage retains two groups of four. The
side path keeps the earlier grouping.

The third warpgroup skips the immediate wait
on even stages. On each odd stage it waits until
at most the current stage's groups can remain.
With a single commit it waits for at most one.
On the final stage it first waits for at most
two and releases the previous stage. Then a wait
for at most one ensures the first of the current
two groups is complete before writing W5. The
first group uses the second shared panel, where
the final 8192 bytes of the X region now become
the W5 destination. The other two warpgroups read
disjoint slices of X. The remaining matrix group
uses the opposite panel. Keeping the last split
is therefore part of the lifetime proof.

Each group still waits for all its matrix work
before using the accumulator. The projection
uses the same 128 starting values, 16 coalesced
reductions per thread, and the original release
of the second physical stage. The last visit
uses the same final row mapping. There is no
projection carry into a different iteration.

## Compiler experiments

The small CUDA 13 builds first tested a runtime
choice of commit size inside the old loop. The
compiler reported C7519 serialization. Four
versions with a captured stage lambda had 656
through 720 bytes of stack per thread and spilled
registers. With the macro, ending the loop at
twelve and peeling four stages still gave 48
or 64 bytes of stack with spill traffic. The
fourteen-stage loop with two peeled stages
avoided both issues. Carrying sixteen projection
words in a separate probe raised the routed
register count to 168. Carrying eight used 166.

The complete candidate changed one of 54 kernel
bodies in each toolkit when compared with
cba6eb57. The routed closing kernel dropped
from 164 to 161 registers. Its disassembly went
from 3304 to 3208 instructions in CUDA 13.4.92,
and from 3360 to 3264 in CUDA 12.8.93. There
was no stack or local allocation. All 806 static
integer matrix operations still use saturation.
All 1564 checked mix operations have opposite
source parity. The change in commit boundaries
preserves the panel and arithmetic order.

## Checks

I compiled the candidate's scheduling expressions
into a CPU trace and modeled pending groups,
both physical stages and the W5 overlay. Across
the three groups this counted 51 commits and 48
releases for the square, 60 and 48 for the side.
Both traces detected seven injected errors each.
The dependency graphs drained all 107213568 nodes
of the live opening and all 103893504 nodes of
each other schedule. Seven deliberately broken
graphs had a cycle or mismatched count.

The routing checks covered 5040 cluster assignments.
I also checked all 128 refill destinations, all
101376 positions of the previous finish, and
73101 entry cases. Each host object passed 114
simulations and detected eleven faults. Separate
suffix checks covered 15 scenarios with 26 CPU
progress patterns and 14 sizes. The arithmetic
model matched 512 small outputs, eight standard
digests, six activation prefixes and three more
Rust digests. The CPU checks cannot establish
actual device ordering or speed.

The route, early transfer return and prior output
completion use AbdelStark's 15ad33b1 and 71de2f3a.
The input retry and vector refill come from
dadon's fa7fc20d. The paired launches and final
work distribution derive from 3d0960da and
be2274ea by 0xChqrles. I retain the admission
check, two-slot replay and bounded saturating
arithmetic from 6da32bca and c4e58fff.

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
