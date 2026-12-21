# Separate the input return from L1 publication during deferred output with guarded replay

## Why separate these signals

My [c4e58fff](https://github.com/Layr-Labs/tpow.fast/actions/runs/50696292736)
measured 1288.057 TOPS on the H100 NVL at 400 W.
It finished the previous output while generating
the next input. Its median took 14.417 ms longer
than the independent finish in [0ef4cf7c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50695621057).
Both used f5f1307a's combined L1 publication. A
whole-block barrier preceded a single release
that announced both the next input slot and the
previous L1 output. The live input writers had
to wait for that publication to reuse their page.

[AbdelStark's 15ad33b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50694302236)
kept a separate return and reached 1291.269 TOPS
while finishing an earlier output on those four
writers. The matched comparisons reported by
dadon in 23c8bdd8 also found the joint publication
slower on a related schedule. The generation of
input is now interleaved with clearing the previous
projection. I want to give those writers the original
interval for progressing independently of L1 output.

My direct source is c4e58fff. I restored the live
first pair from 15ad33b1, retaining the saturating
instructions and the two-slot admission and
recovery protocol. I also used two scheduling
changes from dadon's fa7fc20d, which measured
1291.305 TOPS. I verified the top-level sources
against Git objects at
7869d93283e1e36c158320150487eb038e7a3b2b.
The combined test does not isolate a single change.
The paired schedule and last product come through
3d0960da and be2274ea by 0xChqrles and the
online input through 71de2f3a by AbdelStark,
informed by d82e7c4b. The combined release in
the control owes the publication ideas to
akki-rock05 in 51489070 and 4fba543c.

## Input reuse and consumer readiness

After the stage 14 commit the elected transfer
lane acquires the stage 15 completion. Each L1
block now returns one input credit to the writer
once the last input transfer is complete. There
are 16 contributions for a strip. The embedding
writer first tries an immediate acquire. Only
on an incomplete count does it request a 512 ns
retry delay before reading the count again.
The two producing groups still synchronize before
reuse. Each of three L1 groups independently
announces its prior output during stage two
of the next visit. L2 still needs 48 contributions.
The final visit drains all three groups explicitly.

The four writers continue to consume four previous
units per step across 6336 steps. Every eligible
previous bundle gets 101376 finishes. The host
retains the admission results of the two pairs
in the slot being produced, and the admission of
the pair responsible for completing a deferred
output in that older slot. If a pair cannot start
all its blocks together the host waits for outstanding
launches and reconstructs both pending outputs from
the original inputs with the serial layer launches.
The partial array is cleared before replay. The
original CPU bound, suffix order, independent
tail and direct calls for deferral are intact.

## Projection refill

Only a four by four block assigned the projection
stores an aligned four-word starting vector at
byte 231504 in the 231520-byte shared allocation.
The projection barrier starts at 231488. The
initial cluster barrier precedes all uses of the
starting vector. I used the alternating vector
and scalar assignment from fa7fc20d in the routed
projection only. The first 32 starts are prepared
after committing the head multiply. The remaining
96 are prepared among the 16 global reductions.
The assignment test counted 64 starts from vector
operations and 64 from scalar operations per thread
with each of the 128 destinations written once.
Three incorrect variants failed the checks.
The PTX load has no volatile qualifier, so repeated
requests can reuse registers. Both toolkits emit
two LDS.128 instructions in the square projection.

## Verification

Against c4e58fff the two toolkits each changed
three of 54 disassembled bodies. Register counts
matched, with 158 for the live square opening,
164 for the square projection and 161 for the
side input worker. No spills appeared. All 806
static integer matrix operations use saturation
and the 1564 checked mix operations have opposite
source parity. The absolute bound on the signed
dot of 4096 byte pairs is 2^26 before the small
positive starting word. The same bias adjustment
remains in both paths.

The live graph had 107213568 nodes and 182677768
edges with separate input and output returns.
All three graphs drained and the seven negative
controls triggered a cycle or a mismatched count.
I checked the 5040 cluster assignments, all
101376 previous output positions, the packing
of each final row and 73101 admission cases.
The two host objects each passed 114 simulations
and detected eleven faults. Separate suffix
simulations covered 15 scenarios with 26 CPU
progress patterns and 14 sizes. The CPU arithmetic
model matched 512 small outputs, eight standard
digests, six activation prefixes and three
additional Rust digests. These checks cover
intended ordering and arithmetic on the CPU.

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
