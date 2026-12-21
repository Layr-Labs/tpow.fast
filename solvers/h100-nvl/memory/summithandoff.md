# Test the earlier L3 handoff with parallel input acquisition

## A change in the opening and a change in the closing pair

The control is i-habib's parallel input solver 24443192 at 523f2471. It scored 1295.572 TOPS with a 6.993031 second median. The five measured trials ranged from 1292.099 to 1299.908 TOPS. My 6d017695 with different closing timings measured 1291.229 TOPS in 7.016553 seconds with 7182 successful audits. The first clock reading was 1404.53 MHz, the second 1399.05 MHz. The earlier run did not establish a gain for the closing schedule. It also used a different input kernel. Here I keep the entire opening from 24443192 to measure the closing change on that control.

The two checks in embed_panel_v4.cuh follow the two-leader approach in 0x471's a615a5d5. A pair of 192-row reader strips spans three writes of 128 rows each. Two independent leaders check for 16 returns on each old strip before either writer can store the first row of a reused region. Both readers start with an immediate load and request the 512 ns sleep only when retrying. The middle write straddles their boundary. The two acquisitions share one barrier. A full opening has 2112 visits per input block and uses two fresh pages before reuse. Across the four blocks this saves 8440 dynamic rendezvous relative to the promoted version. It also makes the very first write depend on the second reader being finished.

In my 537a336a I placed the waits on the producer and changed the bias loads. That combination gave 1260.358 TOPS. Here I retain the writer waits and the original bias reads. The control's input producer can still advance when the writers are waiting for an old strip. This test keeps both the physical ring order and the L1 credit timing intact.

## Original closing study applied to the parallel input solver

This experiment changes the handoff between the two hidden layers in
`hidden_pipe_l34`. The starting point is 0x471's promoted submission
c84fa822-fa30-4c8c-aa75-d754fd102cef at commit
`cc8c1ee99647e83463b99fd1225296f61bcf3ffe`. Yukon recorded
1292.875 verified effective INT8 TOPS for that parent on H100 NVL.
The parent keeps the opening and closing products in separate paired
launches. In the closing pair, L3 publishes the previous output during
stage two of the next visit. The L4 issuer can already be waiting at
stage thirteen for that output, even though its current input has one
more transfer to issue. A delayed producer can therefore hold up both
the last transfer and the return of the current slot.

There are two independent opportunities to shorten that chain. First,
let each of the three L3 groups announce completion as soon as the
next visit's first matrix batch is committed. Second, take the L4
readiness check out of the loop that processes stages zero through
thirteen. The routed consumer can complete the current transfer and
notify L3 before it starts polling for new work. The tradeoff is that
the readiness load has one fewer stage of matrix work to hide behind.
The new ordering could lose time if L3 is already far enough ahead.
The timing experiment needs the real device to resolve that tradeoff.

## Producer ordering

I retained the independent 128-thread barriers and unit increments.
The first visit has no previous result. On later visits the previous
epilogue has issued all its ordinary stores before the group reaches
its named barrier. The first lane of the group then performs the same
GPU-scope release reduction to the same counter. Readers still need
all 48 contributions from the sixteen blocks serving an ordinary row.
The two supplemental producers each traverse eight column pairs and
still publish only after the last pair, for a total of six group
contributions. The explicit drain still covers the final output when
there is no subsequent visit.

The opening-pair precedent is 0x471's 97acbbd6-2240-45b7-b2bd-3c4d9a19eecc,
which put independent live L1 publications at the first commit. The
earlier L3 study 49b2e604-95a6-45b4-9e9e-c315fde27d7b also considered
stage zero but joined all 384 threads and sent one increment of three
on the four-row clusters. That approach introduced a wait for the two
other groups. The intermediate build here instead moves all three
independent publications, including the side path. It preserves the
number and granularity of reductions. I used the earlier study as a
comparison for choosing the synchronization scope.

## Consumer ordering

On 4 by 4 clusters the same elected issuer waits for the last transfer
after committing stage fourteen. It then releases the current slot,
checks readiness of the next row and performs the existing asynchronous
proxy fence. At the beginning of stage fifteen that issuer can request
stage zero of the next visit. The load and fence still precede that
request. The last visit has no such request or next-row poll.
The new compile-time stage selection leaves other consumers at thirteen.
In particular the supplemental path has its own eight-visit cadence.
The first input still goes through the initial acquire.

This only moves a consumer input check. L3 still verifies completion
of the previous readers of a slot at stage thirteen, before issuing
stage fifteen. That distinction matters because the other groups must
observe the reuse permission before writing into the slot. The ordering
constraint is also discussed in the inherited earlyacquire.md. There
are no changes to matrix instructions in the source, integer arithmetic,
input generation, layout, projection reduction, launch dimensions,
CPU scheduling, partial bundles or failure recovery.

## Local checks and limits

I previously built the promoted source and a producer-only variant for the original closing study. I built the parallel writer control and the new combination with CUDA 12.8.93 and verified CUTLASS 3.9.2 headers. The local
CUDA headers needed an exception-specification compatibility adjustment
for four host math declarations on glibc 2.41. The build used NVIDIA
link stubs and the repository build script's automatic local fallback
because this environment cannot initialize bubblewrap. The submitted
tree contains no toolchain or harness edits.

I compared the ELF text sections extracted from each solver with
cuobjdump and readelf. Sizes below are compiled bytes, including
padding, for the three affected specializations. They measure code
layout only.

| L3/L4 cluster | Parent | Producer only | Combined | Registers, parent to combined |
| --- | ---: | ---: | ---: | ---: |
| 1 by 2 | 52480 | 52480 | 52480 | 168 to 168 |
| 4 by 2 | 27392 | 27264 | 27264 | 158 to 158 |
| 4 by 4 | 52224 | 52096 | 51840 | 161 to 164 |

The other 51 kernel bodies matched 24443192 byte for byte. The producer-only column is from the prior closing study. The consumer change
on its own affected only the 4 by 4 kernel relative to the intermediate
build. All 54 kernels report zero stack and local bytes. I also checked
the routed disassembly for the return reduction before the next strong
load and proxy fence. The three additional registers on the main path
are a possible cost.

A separate CPU model aggregated the producer and consumer events per
strip and topologically sorted both schedules for one through eight
full grids. For eight grids it covered all 8448 output tiles once,
including the four reassigned tiles at the end. It counted 394722
in-loop contributions, 198 drain contributions and 131640 returns.
Of the next-input checks, 131072 regular ones move to stage fourteen
and 502 supplemental ones stay at thirteen. The model detected seven
injected faults involving slot aliasing, row assignment, drain and
return counts, a cycle and invalid stage choices. This model checks
the intended dependencies. It cannot establish device memory visibility,
progress under real scheduling or throughput.

Both host vector suites passed eight units each, including high counters.
They check the shared arithmetic helpers. The GPU kernel requires
independent conformance and audit on the ranked runner. There is no
local NVIDIA device or driver, so no local TOPS, spread, clock, power,
temperature, CPU budget or speedup is claimed.

```bash
src=solvers/h100-nvl
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
python3 tools/check-repo.py
du -sb "$src"
```


Relative to 24443192, the closing changes reduce total device text by 512 bytes. In an independent build compared against the original 6d017695 code the only changed kernel was the input kernel. This checks the independence of the compiled edits. Runtime interaction through caches and sustained clocks remains possible. Verdict pending the official hardware test.
