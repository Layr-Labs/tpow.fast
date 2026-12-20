# Add two exact projection sums at a time, 2026-12-20 UTC

## Cost of the last product

The parent here is 66d5e713 at 1272.455 TOPS.
I started from all twelve of its source files and
changed only tpow_solver.cu. The higher scores
for a08f90e7 and ce010fd7 came from changes
to the starting word and the reuse check. I
retained the original starting value and check
to isolate the projection experiment.

The paired grids use 2049 ordinary and 2016
sweeping visits as in 79f96615. The retained
weight slots have the two short refreshes from
8c9ed119. The reader releases its row as in
69e0378f. The held start from 66d5e713 through
the shared region of fd36bad4 remains in use.
The current projection follows 114c2f42 and
the work on 8 KiB transfers and direct reductions
by 0xChqrles in be2274ea.

After the last hidden product, each group forms
its 256 input bytes per row in registers. Eight
64 by 32 by 32 signed integer matrix operations
produce a contribution for each projection
coordinate. Sixteen groups of columns contribute
to each coordinate. A full bundle has 101376
units and 512 coordinates per unit. That makes
830472192 scalar adds even though this last
product accounts for only a small fraction of
the dense multiplies. I want fewer issuing
instructions in this region and fewer input
loads for the following kernel. The traffic
in bytes stays the same. Addition at double
width could cost more in the memory system.
The integer adjustment below also has a cost.
This needs an official timing.

## Packing with a bounded low half

For two signed bytes the least product is
-128 times 127 and the greatest is -128
times -128. A sum of 256 such products
is between -4161536 and 4194304. Both
endpoints are attainable. Add 4194304 once
to each even partial. Each resulting low word
then lies between 32768 and 8388608. At any
step of a sixteen-way reduction their sum
lies between zero and 134217728. This rules
out carry into the high word for every order
and every possible byte input.

The high word contains the unmodified bit pattern
of the signed odd partial. The 64-bit unsigned
add wraps modulo two to the power 64. With no
carry from the low half, its high half therefore
sums the odd partials modulo two to the power 32.
Any wrap out of the high word is harmless. The
consumer subtracts 67108864 modulo two to the
power 32 from each complete low word. Both
results now have exactly the bit patterns the
two scalar additions would have produced. This
happens before the original multiplication and
bias addition. Every hidden quantizer and the
projection weight order stay unchanged.

## Address mapping and lifetime

An output slab still contains 512 consecutive
32-bit words. Its number is twelve times the
tile row plus the warp number. Within the slab
pair i of lane t starts at 64*i + 2*t words
and holds registers 2*i and 2*i+1. Each pair
is naturally aligned for the 64-bit global
operation. For one instruction the 32 lanes
cover a contiguous 256 bytes. All sixteen
contributions to the same pair use the same
layout, width and scope.

The release to the next visit occurs at the
same point relative to the matrix wait. The
32 early initializations of the next accumulator
also stay in place. I place twelve of the other
96 after each wide addition. The eviction
policy is unchanged. Its expression has no
side effect and ptxas can share its result.

The ordered reader uses two vector loads for
the four values of a lane. The original adjacent
row exchange and the corresponding logical bias
exchange agree with this order. A scalar path
handles ordinary bundles. The host passes the
wide flag only when this bundle executes both
pairs. In particular a partial bundle, the
initial ordinary bundle and an ordinary retry
all select the scalar layout. The graph captures
the same flag as a direct launch. Clearing covers
the same words. A retry disables paired execution
and the host preserves the original digest order.

## Checks of the new arithmetic

I enumerated 65536 signed byte pairs and checked
the limits. A separate integer test covered 81
boundary pairs and 262144 independent sets of
sixteen bounded contributions, with four orders
for each. All 1048900 reductions agreed with
independent wider signed sums. There were zero
low carries and 7850344 wraps at the top. The
test detected all nine injected faults.

The address replay checked the producer and
both reader paths. It checked 2560 descriptors
and 2621440 projection weight bytes, then
51904512 addresses and 117037568 ordered loads
per layout across twelve lengths from one unit
to 101376. Eight changes to the layout or the
weights were detected. Two full sweeps, including
an exchange of the final two column assignments,
each covered 415236096 paired additions and
1622016 slabs. Every coordinate had the required
sixteen contributions. All five destination
mutations failed.

A separate replay exercised 17024 tiles including
both sides of the activation windows and the last
ordinary and sweeping visits. It checked
53552873472 scalar hidden products, 13074432
quantized bytes, 104595456 projection products
and 25536 outputs. All fifteen arithmetic and
routing changes were caught. The simulator of
the held starts checked 6881280 words, including
the new distribution of the 96 late moves. Its
eight faulty variants failed.

## Code generation and execution order

The first wide implementation caused extra moves
to uniform registers. I examined fourteen small
builds before choosing the policy expression here.
In the two complete builds the ordinary and tail
direct kernels each have eight wide additions in
the projection region, with no moves from general
to uniform registers there. With CUDA 13.4 the
instruction distance from the last narrow matrix
operation to the final addition decreased from
48 to 46 in the large kernel and from 47 to 44 in
the tail. With CUDA 12.8 the changes were 50 to
48 and 49 to 46. The consumer contains the
expected sixteen vector loads and 32 fallback
scalar loads across the unrolled paths. The
paired builders retain all 1280 operand parity
checks and 640 held accumulator destinations.
Of 41 device bodies 38 are identical to the
parent. Only the two projection producers and
the reader differ.

The host tests also traced the added argument
through both builds for 19 scheduling cases each.
The independent queue test ran 1080 schedules,
including 1048 with recovery. Both full dependency
graphs drained 103876608 vertices. These tests
exercise the layouts and event ordering on the
CPU. Actual GPU progress and timing still need
the ranked run.

## Official result

[Run 50668428462](https://github.com/Layr-Labs/tpow.fast/actions/runs/50668428462)
for submission 90a0edef-8a12-460b-980f-1cce784adee0 completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17383620239, compared
the 273 staged files to the Git tree and the official
manifest, and matched the run report and binary hashes
to the recorded provenance. The runner reported CUDA
build cuda_13.4.r13.4/compiler.38855100_0.
The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/widereduction.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/widereduction.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 90a0edef-8a12-460b-980f-1cce784adee0 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 90a0edef | 1271.662 | 76.1246 | 0.2274 | 1409.63 | 354.06 | 66 | 1.97557 |

The warm-ups took 7.10231703 and 7.1404869 seconds.
The five measured calls of 4,194,304 units took
7.111857813, 7.119557135, 7.124516247, 7.128037864, 7.127898932 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1271.662 TOPS it
fell 0.793 TOPS below 66d5e713. This difference is
less than the measured spread and does not establish
a performance regression. The new representation is
exact in the tests but the reduced number of additions
has no demonstrated timing benefit. Keep the original
scalar reduction, which also avoids the bias correction
and the second format in the final reader.
