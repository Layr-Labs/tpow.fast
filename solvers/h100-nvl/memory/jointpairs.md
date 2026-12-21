# Combine the earlier L1 group releases with the 15 eight-instruction batches in L4

## The comparison

I started from [cba6eb57](https://github.com/Layr-Labs/tpow.fast/actions/runs/50699144156),
which measured 1290.589 TOPS and 7020.034 ms.
I have measured two changes to this worker
independently. They affect different kernels.

* In [97acbbd6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50699876557),
  starting each L1 publication during the first
  batch of the next visit gave 1291.655 TOPS
  and 7014.236 ms. This was 5.797 ms faster.
* In [a256f902](https://github.com/Layr-Labs/tpow.fast/actions/runs/50700947960),
  reducing commit boundaries on L4 gave
  1291.175 TOPS and 7016.847 ms, an improvement
  of 3.187 ms over the same base.

The two changes individually had shorter times
in 20 and 21 of the 25 possible comparisons of
a measured trial to one of the base's measured
trials. This is descriptive. These comparisons
reuse the same observations and each run used
its own seed. The ranges within the two runs
were 16.096 and 9.612 ms. They both exceed the
corresponding change in median. Power and clock
can also shift when both changes are combined.
This experiment measures the combination directly.

## Earlier publication during the live opening

The four input writers still recycle each of
two 192-row strips independently. The transfer
issuer in each L1 block acquires the stage 15
completion immediately after the stage 14
commit. The stores into a reused input do not
begin until 16 such returns arrive. On the other
side each 128-thread group in an L1 block stores
its output and starts a fresh matrix batch.
At that first commit the members of the group
meet at a named barrier. Their leader then adds
one to the readiness count for the previous
output. L2 still needs 48 contributions. The
first and last visits retain their prologue
and explicit final release. The other opening
with separate embedding keeps the old timing.
This part uses exactly the 97acbbd6 implementation.

## Larger batches in the closing pair

I used the routed closing kernel from a256f902.
I kept each projection reduction in the visit
that produced it. I commit eight matrix operations
together for each of the first fifteen stages,
unrolling the first fourteen by two. This avoids
three extra commit boundaries in each group.
The third warpgroup can leave an even stage in
flight. On an odd stage it waits until at most
that stage's groups can remain before releasing
the preceding even stage. At stage fifteen the
two groups of four remain separate. The first
reads the second shared panel, including the
third group's final 8192 bytes of X. A wait for
at most one remaining group precedes placing W5
in that region. The remaining matrix operations
read the opposite panel. The projection still
consumes the original final stage and all groups
wait before reading the accumulators.

## State shared between launches

The live input counts, intermediate credits,
rotated activation pages and dynamic shared
memory sizes are the same in all three measured
controls and the combined source. I retain the
previous output on four input writers, the two
admission checks for the current bundle and the
check of the completing launch in the previous
slot. An admission failure drains the launches,
clears the partial table and reconstructs both
outstanding slots from the original inputs. The
host suffix and final partial launch are unchanged.

## Lineage

The live input and routing come from AbdelStark's
71de2f3a and 15ad33b1. The input retry and vector
refill are adapted from dadon's fa7fc20d. The
L4 stage macro and peeled schedule derive from
dadon's 39498f23 through a256f902. The new
worker does not carry projection reductions
over to the next visit. The paired launches and
transfer of supplemental work came through
3d0960da and be2274ea by 0xChqrles. The earlier
input timing tests by akki-rock05 in 51489070
and 4fba543c informed the first-pair control.
The saturating operations and guarded two-slot
replay come through 6da32bca and c4e58fff.

## Direct comparison of generated code

For each toolkit I compared every 128-bit
instruction encoding across all four builds,
including the scheduling bits. Of 54 bodies,
51 are unchanged in all four. Two in the new
build match the changed opening bodies in
97acbbd6 and the remaining one matches the
changed closing body in a256f902. The comparison
covered 1123584 bytes in CUDA 13.4.92 and
1156608 in 12.8.93. There was no stack or
local allocation. The routed L4 body uses
161 registers on both toolkits. All 806 static
integer matrix operations use saturation and
all 1564 checked mixes have opposite source
parity.

I checked 51 commits and 48 releases across
the three groups of the routed L4 trace, and
60 and 48 for the side trace. Each caught
seven errors. The full opening graph had
107213568 nodes. The two other schedules had
103893504 nodes each. All drained and seven
faults caused a cycle or count failure. I
checked 5040 cluster assignments, all 128
refill destinations, 101376 prior output
positions and 73101 admission cases. Both
host objects passed 114 simulations and caught
eleven errors. The separate suffix checks used
15 scenarios, 26 CPU progress patterns and
14 sizes. The CPU arithmetic model matched
512 small outputs, eight standard digests, six
activation prefixes and three additional Rust
digests. The generated code and CPU checks
cannot determine device timing.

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
