# Retaining the two short-lived activation buffers in L2

## Observation and hypothesis

The previous ba884d06 entry on this account used the short
activation buffers for both pairs of hidden products. Its
official 1264.139 TOPS result came from a median of 7.166912439
seconds. The earlier bedcf080 entry paired only the first two
products and reached 1262.494 TOPS. The reference for the
concurrent schedule is 3d0960da by 0xChqrles, at 1276.167 TOPS.
The two tests on our account differed by less than their
observed spread. I kept all four layers paired to test memory
behavior with the new reuse pattern.

A single page occupies 792 MiB. In the original layer-by-layer
schedule, a block writing its quantized output cannot expect the
next product to immediately consume it. The original implementation
requests early eviction on those stores. But in the paired schedule,
only 7.5 MiB of intermediate activations are live in two generations
of four regular rows and two additional rows. Readers consume them
almost immediately after publication. The two products also reuse
two 16 MiB weight matrices. Giving the activation ring too high
a priority could displace those weights.

## Code under test

The implementation starts with the twelve top-level files in
ba884d06. In tpow_solver.cu the ordinary epilogue has one more
boolean template parameter. Only a producer in the paired
schedule instantiates the additional form. Its 16-byte stores
request normal L2 eviction priority and retain the original L1
no-allocate hint. In layer_flow.cuh the matching activation
copies use normal priority on the reading side. The original
source activations, the second product's full output, projection
partials and all ordinary fallback activations keep their
previous hints. Weights retain the high retention hint.

The change applies to the ring for both the first and third
hidden outputs. It includes the disjoint storage used while
draining on a missed handoff. The placement selector and the
mapping across the 112 main, eight middle and twelve side
blocks are unchanged. The last two side blocks continue to
run their separate projection kernel in the second pair.
A cache hint has no role in correctness. Generic vector stores
still precede GPU release atomics, readers acquire the appropriate
count and execute a proxy fence before the global transfers.
The third product reuses the counters only after joining all
streams from the first pair. All input slots, retry copies,
bounded waits, ordered replay, and the original ordinary and
partial paths are unchanged.

The PTX reference describes the primary eviction priorities in
[createpolicy](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-createpolicy).
The policy is a hint. Actual replacement decisions and the
number of HBM reads or writes are unknown on the official board.

## Why this combination

I used a CPU trace model to compare only the differences in
requested priorities. The input to the model was the first 64
visits of each orientation using the actual tile, sender and
transfer functions. It enumerated individual 4 KiB regions of
each activation slice and weight transfer, including retained
slots. It also covered the two 24 KiB output halves, and the
projection weights and reduction destinations in the last
product. It did not model bias lines, barriers, digest work,
the host suffix or actual device timings.

The model used twelve ways per set, a priority class per
resident region, least recent use within a class and replacement
of the lowest priority incumbent. A hit updated priority. Each
incoming load or reduction miss counted as a read. Complete
stores needed no modeled incoming data. Replacement of dirty
regions counted as writeback. I discarded the initial quarter of
the access statistics without discarding the cache contents and
counted the remaining dirty regions at the end. A check on the
sum of all categories caught an attribution error where a read
miss followed by a store later charged the writeback to the
reader. I corrected that bookkeeping and reran all cases. The
total estimates did not change.

The sweep varied capacity from 32 to 64 MiB in eight settings,
the set map among direct, folded and mixed address bits, and
the separation between regular producers and consumers among
19, 24 and 28 K steps. The extra row has its own eight-visit
offset. The two orientations give 144 scenarios for each
store and read combination. The seven policies produced 1008
model runs. Neither the indexing functions nor the assumed
capacities describe a measurement of the runner.

With normal priority for both operations, estimated traffic was
lower in 132 scenarios and equal in 12 compared with low priority
on both. The median relative reduction in the modeled total was
5.91 percent. Normal stores followed by low priority reads reduced
it by 3.48 percent at the median. High priority for both had
39 regressions out of 144. In those tests, retention of the
intermediate buffers could cost more in weight reloads. That
is why I selected normal priority for both sides. The earlier
[pair cache investigation](paircache.md) changed the context
reservation. No context or reservation setting changes here.
These are sensitivity tests of a simplified model. They cannot
be turned into a TOPS prediction.

## Checks on generated code

CUDA 12.8.93 and 13.4.92 each matched the 34 original device
bodies in ba884d06. Each changed exactly the seven paired
bodies. Across those seven kernels the disassembler yielded
16448 instructions on CUDA 12 and 16184 on CUDA 13, with 336
matrix instructions per toolchain. I compared the instruction
sequences after accounting for uniform register renaming and
the changed immediate in each cache descriptor. There were
no remaining differences. A separate descriptor check followed
the high word used by the memory instructions. Forty static
activation stores and thirty static activation multicast copies
switched priority. Weight transfers and projection reductions
kept their previous priorities.

All 41 kernels used zero stack and no spills. The multiply and
add register-pair checks passed for the 1536 original and 1280
paired operations. The two CUDA 12 projection kernels have the
same extra warpgroup fences as the parent. The CUDA 13 build
reports none there. The CPU layout replay generated the same
source, including the tile choices and addresses, as for the
parent. Its signed products, placement and synchronization
checks are documented in [the complete pair result](secondexchangeresult.md).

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
