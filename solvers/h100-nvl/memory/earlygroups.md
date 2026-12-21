# Publish completed L1 groups at the first commit while returning input credits separately

## Which wait is on the critical path

In [0ef4cf7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50695621057),
the adjacent four-block input producer and L2
both waited for the same signal from L1. It
measured 1290.703 TOPS. Each L1 block contributed
three credits at once after a split barrier. That
protocol placed the contribution just after the
first matrix commit of the next visit.
The earlier experiment f5f1307a measured 1285.921
with the same release scheme on an older routing.
The joint signal combines two changes in when
a waiting group can proceed. It can start the L2
transfers sooner than the stage two publication,
but delays input reuse until after the L1 stores.

With a previous output to finish on the four
input writers, the joint scheme measured only
1288.057 in [c4e58fff](https://github.com/Layr-Labs/tpow.fast/actions/runs/50696292736).
It makes sense to keep the separate input
credit, especially given dadon's comparison
in 23c8bdd8. My direct control is
[cba6eb57](https://github.com/Layr-Labs/tpow.fast/actions/runs/50699144156).
It measured 1290.589 TOPS and passed 7182 audits.
I want to retain the earlier L2 readiness as well.
I moved just the three individual L1 publications
on the live opening pair. The first opening
without concurrent input generation keeps the
original stage two timing. The second pair and
the side writer use the same source as the control.

## Per-group publication

Three groups of 128 threads in a block are each
responsible for 64 output rows. At the end of
the visit a group finishes the old activation
stores before it issues the next first matrix
batch. Once that batch is committed, its members
meet at the existing named barrier for that
group. The leader issues the release reduction
for the previous strip. There is one contribution
per group and 16 blocks for a total of 48.
L2 still acquires the same full count, so a group
that has yet to store a row prevents the reader
from passing the wait. The first visit has no old
output to publish. The last visit uses the original
explicit drain. Moving the release reduces the
work on the path from the previous L1 epilogue
to L2's acquire, with a possible cost from issuing
a barrier and a global reduction sooner in the new
tile. Keeping the separate counters makes this
timing change independent of input reuse.

The input producer still requires 16 contributions
from the blocks that read the input. Each elected
lane acquires the last transfer after its stage
14 commit. The input writer reads immediately
and requests 512 ns of retry delay only if short
of the count. The previous projection is still
completed on the four input writers across 6336
steps. Recovery retains an extra word in the prior
slot to check that this completion was admitted.
A failed paired launch drains the stream, clears
the partial table and replays all outstanding work
from the original inputs using the serial layers.

## Checks and limitations

I regenerated the dependency model with the
publication point extracted from the candidate
and checked 107213568 nodes and 182677768 edges
on the full live pair. It accounted for 405504
group publications and 135168 input returns.
The other opening and closing schedules each
drained 103893504 nodes. Seven injected faults
caused a cycle or a count mismatch. The tests
also checked 5040 cluster assignments, all
101376 positions of the previous finish, the
128 accumulator starts and 73101 admission
cases. The routing test caught six deliberate
faults, the finish test four and refill three.

I compared the 54 disassembled bodies with
cba6eb57 in CUDA 12.8.93 and 13.4.92. Exactly
two bodies changed on each. With CUDA 13 the
live square went from 1792 to 1784 instructions
and the combined side kernel from 8072 to 8080.
Registers stayed at 158 and 161 respectively.
With CUDA 12 the square went from 1832 to 1824
and the side from 8552 to 8560. The live square
went from 158 to 160 registers. Neither build
spilled. All 806 static integer matrix operations
use saturation, which preserves the bounded sum.
All 1564 checked mix operations have opposite
source parity. The two host objects each passed
114 simulations with eleven detected faults.
Separate suffix tests covered 15 scenarios with
26 CPU progress patterns and 14 sizes. The CPU
arithmetic checks matched 512 small outputs,
eight standard digests, six activation prefixes
and three further Rust digests. These are checks
of the intended protocol and generated code.
An actual device is needed for timing and audits.

## Earlier work

The route, separate input release and previous
output overlap come from AbdelStark in 15ad33b1
at 1291.269 TOPS, extending 71de2f3a. The vector
refill in the routed projection and input retry
follow dadon's fa7fc20d at 1291.305. The two
paired launches and transfer of the final work
come through 3d0960da and be2274ea by 0xChqrles.
The joint publication control uses ideas from
akki-rock05 in 51489070 and 4fba543c as well as
our earlier ddb2d71d. The guarded replay derives
from 6da32bca with the two-slot extension from
c4e58fff.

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
