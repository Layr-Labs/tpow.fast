# Extra capacity in complete workers, 2026-12-19 UTC

## Hypothesis before editing

The high-clock tests found two potential improvements in separate
parts of the projected pair. The [22-column schedule](deeperrows.md)
gained 0.583% and the [change to the last four blocks](fourblocks.md)
gained 0.627% on separate controls. Integrated into one worker this
could be about 0.5% over x101s if the two savings survive under
full power load. The [opening capacity](openingdepth.md) and
[paired side launch](openingfour.md) variants might have a
similar effect. Start with the same CUDA grid fallback, graph
policy, selected cluster order, per-request weight preparation
and optional CPU suffix as x101s. Require a comparison with
ready43 as well as x101s, and keep both as exact byte controls.
Test across clock rates before considering a new entry.

Add each change to the full worker source in scratch builds.
Keep the previous partial grids. For the primary ring check
the first or last transferred column and both 128-byte panels,
including at the first return and after every wrap. Confirm the
issuer receives the return before stage 14 and all output owners
observe it via the ready barriers. Maintain disjoint fast and slow
regions and the gate placement in the unused end of the temporary
activation buffer. Test the final choice on whole workers, including
forced recovery in the isolated kernels and the real full call
boundaries before deciding on a new entry.

## Initial integration

Before timing the combinations, check resource usage on two
full workers. dp115a uses mp111a with af113c and dp115b uses
mp111q with af113d. This covers the 22 and 24 column
rings, both auxiliary projection geometries and the separately
launched group of four in the opening. Use CUDA 13.4.92,
CUTLASS v3.9.2, sm_90a and the same optimization and debug
information flags as x101s.

Both initial integrations compiled with CUDA 13.4.92, using
168 registers in the opening kernel for a and 162 for b.
The combined projection used 157 on both. No reported spills,
no C751 serialization and no local loads or stores in the ten
checked kernels. Both builds had 45 unchanged functions in the
disassembly relative to x101s. Each changed the two main loops,
the opening side launch and both short projection kernels and
added the four-block opening kernel. The disassembly scan found
no suspect uniform registers live across divergent polling paths.

## Selection before compiling the remaining workers

The [projection repeat](paireddepth.md) confirmed gains of
1.203% to 1.492% for five cases. The new openings were slower
than the original at 700 W. Isolate the projection by keeping
the original opening for c through f. Each uses one measured
combination. Test c with mp111j, d with mp111p, e with mp111q
and f with mp111a. The expected saving for each complete worker
is 0.6% at 700 W. Check for saturation or a reversal at lower
clocks. The two initial workers provide matched opening changes
against f and e respectively.

## Cross-checks on the host

Compared the integrated helper code to the isolated cases
using g++ with C++17, -O3, -Wall and -Wextra. For each of six
projections the checks covered 1,145,760 positions, 6,666,240
transfer stages and 486,096 replay tiles with all 35 layouts.
The two modified openings each passed 967,680 plan comparisons,
3,100,672 tile comparisons and 15,482,880 transfers. The tests
include the actual row and column, reuse, phase, bias and
eviction flags, publication and return indices and input panel
selection.

The last four builds each used 157 registers in the combined
projection kernel, 162 in the combined opening, and 168 at most.
All were free of spills and C751 warnings. In each, 47 of 50
device functions were unchanged from x101s. The only changes
were in the combined projection and its two short runs. The
disassembly scan found no local memory instructions or suspect
uniform register overwrites in the checked kernels.

## Whole-worker comparison

The concurrent [batching study](layerbatches.md) records the
exact commands, hash and output checks, time per stage under
Nsight Systems and paired results for these same workers.
Compare dp115c through f against x101s with the original opening.
Compare dp115a with f and dp115b with e for the cost of the new
opening in the complete pipeline. The comparison with ready43
covers a worker without the paired schedules.

## Decision

At 700 W the largest gain against x101s on a complete worker
was 0.281% with SE 0.102 for dp115d. At 310 W it lost 0.224%
with SE 0.139. Neither the 1 by 4 nor the 2 by 2 worker
established a clear gain on both boards. dp115f with the simpler
1 by 4 case had changes of +0.004% and −0.097% respectively.
The isolated gain of more than 1% in one pair did not produce
a compatible half-percent gain in the complete pipeline.
Do not promote this change.
