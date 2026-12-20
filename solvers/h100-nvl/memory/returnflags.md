# Return predicates and groups of eight matrix operations

## Plan, 2026-12-19 UTC

Start from [c403](descriptors.md). In the 2 by 8 ordinary
kernel, branches into the TMA producer and their joins enclose
182 out of 487 loop instruction slots. Look at the rest of the
loop. Preserve one return per peer in the same row or column of
the cluster, including self. Use full-warp roles to remove
control flow around the 96-thread gate. Aim for 30 fewer slots
in the ordinary loop and 20 in projection. Independently try
to reduce the 32 commits per 4096-term product to 16, checking
that the early wait still protects each even buffer. These are
hypotheses for the compiler and hardware. No H100 was available.

emlynsg's 18d29d2d discussed warp-uniform branches and a split
return with a second signal per peer on even stages. I tested
one return per peer on both stages. The public ae9f95ac note
by 0xChqrles proposes groups of eight with a special case for
the last stage of the projection. Keep two groups on both
ends of each four-stage projection unroll. At the time of this
sweep ae9f95ac was pending with no official measurement.

## Release control

a456 through a487 compared four computations of the peer mask
and eight control sequences. These included conditional C++,
packed flags, explicit uniform branches and PTX predicates.
a465 uses separate predicates for arrival, local wait and remote
signal. In a block with M rows and N columns, M is a power of
two. Therefore (tid xor rank) mod M equals zero exactly in the
same row. The xor is smaller than M exactly in the same column.
Only lanes tid < M*N are eligible. Full warps 4 and 8 arrive,
warp 0 waits, then the eligible lanes of warp 0 return credits.
The slots have distinct gate IDs 6 and 7. A new copy in a slot
requires the previous returns including the self arrival. A new
consumer of that slot requires a completed copy. This keeps one
warp from contributing twice before the previous gate completed.

The projection retains its deferred gate 7 arrivals. On t=15 it
reduces to the output buffer. Warp 0 waits for its own reduction
to finish reading, then collects. Warps 4 and 8 supply their
arrivals on the next t=0 after their read waits and the first or
second half respectively. The final turn needs no following copy
and drains all outstanding reductions at exit. Only full grids
use the new role expressions. The actual generated machine code
still has branches for the named barriers, with a predicate on the
remote signal. a465 took 458 and 560 slots per four-stage loop
in the main ordinary and projection paths on CUDA 13.4.92,
down from 487 and 580. This is a static count as in c403.

## Commit sizes and ordering

k488 through k517 separate the register ordering question
from the effects of commit size. I checked the ordering rules
for same-shape operations in the [PTX documentation](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#asynchronous-warpgroup-level-matrix-instructions-wgmma-fence).
Attempts to place the register fence only at entry, once per
four stages or on even stages caused C7519 and serialization,
with 32 native waits in the ordinary loop where a465 has six.
The projection variant k508 split on t=0 within a repeated
unroll, causing a spill and 33 waits. Rejected these versions.

k506 keeps every stage fence. Each ordinary stage has eight
matrix operations and one commit. Projection splits into two
commits on stages 0 and 3 of each unroll, keeping the deferred
read wait location on t=0 and the wait for half of t=15 before
writing W5. Group two can defer the even-slot return until
after both halves of the odd stage are issued. At that point
wait for one outstanding group for a combined odd stage or
two for a split one. That retires the even slot. At t=15 a
second wait for just one outstanding group protects the first
half before the W5 copy. The final zero wait is unchanged.

I checked the actual IGMMA commit flags and wait immediates
on all six full shapes in the linked workers in both toolkits.
The four-stage ordinary commit positions were 8, 16, 24 and
32 with waits 0,1,0,0,1,0. Projection commit positions were
4,8,16,24,28,32 with waits 0,1,0,0,2,1,0 before the extra W5
product. All six full kernels used one accumulator base throughout
the 32 hidden instructions. Sixteen other native functions,
including the short paths, were unchanged from c403.

| Compiler | Main ordinary loop | Main projection loop | Ordinary registers | Projection registers |
|---|---:|---:|---:|---:|
| 12.8.93 | 475 | 580 | 166 | 162 |
| 13.4.92 | 458 | 560 | 166 | 162 |

CUDA 12.8 has the six inherited notices about a register fence
at the projection. Neither version spills. CUDA 13.4 has no C75
diagnostics. The issue grouping affects the commit flags encoded
in the tensor instructions and the wait depth. The instruction
count did not shrink further from a465.

## Checks outside the checkout

Same CPU, compiler flags and sandbox as [c403](descriptors.md).
Each command uses a private output directory. Scripts are
development probes.

```bash
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/k506" sm_90a "$v/v12/k506-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/k506-art/build.sh" rf129
python3 loop.py -a v1?/k506-art/asm
python3 kpark.py k506 c403
bash kcmd.sh k506
```

The role checker extracts the source predicates. It checked
39936 thread roles, 9984 local contributions, 752 remote
arrivals and 196608 simulated matrix operations across full and
short paths. Removing one warp or retaining one extra outstanding
group in the combined case caused assertion failures, as intended.
The dependency graphs separated issue and completion. Ordinary
and projection each covered 499712 requests and 3342336 peer
paths including portable launches. Ordinary had 10493952 events
and 20894504 dependencies. Projection had 10931200 events and
21641888 dependencies including 93696 reductions. Both were
acyclic. Both cyclic controls failed. The c403 descriptor,
transfer and CPU math tests passed including all 512 reference
digests. The model tests expressed synchronization dependencies,
not NVIDIA's hardware implementation.

**Verdict** Keep k506 for integration trials. Reject moving the
register fence and the runtime first-stage split. Inconclusive
for runtime, clock, power, CPU load and TOPS pending hardware.
