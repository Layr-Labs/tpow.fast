# Alternating producers for the second pair of hidden products

## Reason for this comparison

I am extending our bedcf080 worker from a single pair of
concurrent products to two pairs. Its official score was
1262.494 TOPS on H100 NVL at the 400 W setting. Both warm-ups,
all five scored trials, 512 conformance checks and 7182 audits
passed. The score missed the promotion threshold against the
1276.167 TOPS entry 3d0960da by 0xChqrles. It differed from the
1261.065 TOPS parent f135229d by only 1.429 TOPS. That difference
is small relative to the 0.841 percent spread in bedcf080.
The first comparison gives little evidence for a speedup.

The best public entry applied the short-lived activation buffer
to both pairs of hidden layers. It also swapped producers and
consumers for the second pair. These are the two design decisions
I am testing here on the four-row grid from this account. The
hypothesis is that the third layer output can be reread before
it leaves the shared cache. The final product presents a new
constraint. Reductions and projection weight staging increase
the register footprint. They also extend the interval during
which some groups still need the old shared slot.

The 56 plus 56 split in 1c7edbf3 reached 1214.092. Seven rows
in 98d1375c reached 1226.525. Computing the input alongside the
first dense product in 6834b6a6 reached 1066.127. I kept the
separate input product and the 66 plus 66 assignment across
the whole grid used in bedcf080. The input, ordering, host
suffix, digest and ordinary layer kernels remain unchanged.

## Complete row ownership

The first pair uses the same three grids as before. In the
second pair the 48 square readers, eight middle readers and
ten side readers become writers. They read the second hidden
output from the separate bank and generate the third hidden
output in the short ring. The four complete square clusters
and the two supplemental blocks that produced the first
hidden output now consume the third. They compute the fourth
hidden product and its final projection. Two groups of four
regular rows alternate in the ring. Eight consecutive visits
of the two supplemental blocks produce a separate full row,
and that row also alternates between two locations.

The first pair joins all its streams before resetting the two
arrays of 8448 row counters. Both pairs share a sticky retry word
per bundle slot. Only the start of the first pair clears that
word. Publication, retirement and failure handling are as in
[layerexchangeresult.md](layerexchangeresult.md). Each writer
publishes once per warpgroup after an explicit group rendezvous.
A reader acquires all 48 contributions, or six for a supplemental
row, before issuing the corresponding global activation copies.
A writer needs all 16 or two returns before overwriting a row.
The acquire is followed by a global proxy fence before the TMA
reads. No timed lag was added to either product.

Grid concurrency is optional. Every inter-grid wait is bounded
and can also terminate when another waiter reports failure.
A missing input redirects reads to zeroed storage. A missed
return diverts stores to separate space and suppresses future
publications. Original input and second-layer output are
disjoint. Third-layer stores cannot affect either of them.
All four grids of the second pair join the origin stream before
the digest pass. Both pairs therefore participate in the same
failure decision. After the completion copy, any failed bundle
is recomputed from its original input using the ordinary path
before emission. Subsequent bundles disable both pairs. A second
already queued bundle checks its own word independently.

## Why the last two blocks have their own launch

The side grid in the first pair has 12 blocks. Keeping that
launch shape for the third product and the projection put two
different epilogues and the variable column traversal into a
single kernel. In the initial CUDA 13.4.92 compile probe that
kernel needed a 56-byte stack and 212 bytes of spill loads
plus stores. Specializing just the column expression left
spills. Splitting only the two supplemental roles into a mixed
four-block kernel still needed a 40-byte stack and 72 bytes of
spill traffic in one of the versions I compiled.

The fourth grid in the second pair has just two blocks. It
runs one complete cluster on its own stream. Logical ranks
120 through 129 use the ten-block grid, ranks 130 and 131
the two-block grid. Both streams depend on the input event
and the launch of the middle grid. Neither depends on the
other's completion. The new stream has its own completion
event. Graph and ordinary dispatch retain the same fallback
if the additional resources are unavailable.

Each projection block keeps the original order of the two K
halves within a step. At the final step group two finishes the
first half before replacing an 8192-byte activation region with
projection weights. A supplemental reader reuses only slot zero
for its next column, so the overwritten data are fetched again.
The first warp of each group submits one 8192-byte reduction
using the global tile row across the entire eight-page bundle.
Reduction reads retire before their shared bytes can be reused.

## Development evidence

* CUDA 12.8.93 and 13.4.92 compiled all 41 kernels with no local
  stack or spill usage. Both versions matched all 37 pre-existing
  bodies in bedcf080. In CUDA 13 the four new bodies use 164
  registers for the square grid, 159 for the middle, 163 for
  the ten writers and 167 for the final pair. The CUDA 12 build
  adds warpgroup fences in the two projection bodies. CUDA 13
  does not report those warnings. The 1536 original and 1280
  paired quantizer register-source parity checks passed per
  compiler.
* The two-orientation schedule model covers all 540672 tiles,
  8650752 K steps, 35 physical permutations and supplemental
  retention decisions. Its second-pair dependency graph drained
  all 90849792 vertices with 167746298 edges and correct counter
  totals. The separate timeout model covered 360 traces. These
  are tests of the modeled order, independent of GPU timing.
* A fresh CPU replay of the layout and signed products sampled
  64 visits including a page transition, the first visits and
  the end of the last page. Across both pairs it checked
  53150220288 products, 12976128 quantized bytes and 25344
  projected elements. Thirteen injected layout or value faults
  were detected.
* The projection addressing test scattered 830472192 synthetic
  contributions into 51904512 words across the whole bundle.
  It reconstructed the destination mapping and checked the
  sixteen contributing columns independently. A permutation of
  two contributors left the sums unchanged. Duplicating one of
  them instead was detected, as were four other faults.
* With each compiler I exercised the compiled host code using a
  CPU implementation of the CUDA call interface in 19 scenarios.
  The graph checks tracked the dispatch and completion edges
  separately, including the join before the counter reset and
  all four completions before the digest pass. Simulated failures
  included unavailable tail stream, event or kernel configuration,
  failed graph operations and two pending bundles both requiring
  replay. Each scenario covered 5005715 logical units. All outputs
  were emitted in order. This test simulates launches and checks
  their arguments. The official run supplies the device execution.

## Earlier contributions

The reduced returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The selector adapts the
f765239c event search. Earlier selection tests were in
22bb1e48, ce089314 and f70e021d. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the L1 prefetch and projection weight staging.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate reference CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 41 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
