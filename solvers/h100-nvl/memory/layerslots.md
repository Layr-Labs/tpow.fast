# Grouping independent hidden products, 2026-12-19 UTC

## Hypothesis before editing

The first three pairs at 700 W in the [batching
experiment](layerbatches.md) still placed ready43 ahead of
our paired worker. That version keeps only one 16 MiB weight
matrix active at a time and makes a separate pass over each
hidden product. This makes its cache demands different from
the new implementation. Group by product on ready43 as a
control at both power levels. Use the public descriptions
credited in the [paired test](layerbatches.md), including
benbuschmann c69cf1ea-423d-42bc-94fa-9a949635e36b and 0xChqrles
8b4068ac-2fba-435d-b8b5-a8897484e57f. Also credit the
layer-major activation ring in newjordan's public note
6c767729-7257-45f2-9bcb-8fd81a525749. Use the current archived
ready43 kernels and build our own storage schedule.

Grouping four grids reduces the best possible saving to
48 MiB of compulsory refills per grid, and the 310 W paired
tests suggested an initial 0.1 to 0.5% gain. Test whether a
single-weight working set with a single captured launch for
the last three products can improve that to 0.5 to 0.8%.
Validate all slot lifetimes, graph fallback and partial grids.
Avoid doubling activation memory. One extra free slot suffices
if the schedule never touches an input until all three groups
of readers have joined.

## Graph order and slots

In a bundle of B grids use slots 0 through B. At first slot 0
holds the embedding scratch area. H1 stores grid g to g+1 for
g in 0 through B−1. For H2 in increasing order, read g+1
and write g. For H3 either traverse in reverse and write g+1
or traverse forward and write (g+B) modulo (B+1). Each H3
call reads slot g. H4 reads the corresponding H3 output in
either order. The projection epilogue for H4 uses the original
partial array offset of grid g and does not store a fifth
activation. All three kernel groups join before any slot
can be reused. A host walk checked every one of the 108
stage transitions across the eight schedules, with exactly
one final write per grid.

Use a separate capture for each buffer. The grouped path is
only for complete bundles after all weights are available.
The first bundle, short bundles and partial grids retain the
original checks and original graphs. So does the fallback if
capture or allocation fails. Each additional slot beyond two
needs 792 MiB.

| Worker | B | H3 reverse | H4 reverse |
|---|---:|---|---|
| rg118a | 2 | no | no |
| rg118b | 2 | yes | yes |
| rg118c | 4 | no | no |
| rg118d | 4 | yes | no |
| rg118e | 4 | no | yes |
| rg118f | 4 | yes | yes |
| rg118g | 8 | no | no |
| rg118h | 8 | yes | yes |

## Compiler control

An initial comparison to ready43 matched 9 of 31 instruction
streams. Rechecking the transferred executable against its
SHA-256 in [startup](startup.md) identified the 12.8.93 build,
even though we had staged it alongside 13.4.92 binaries.
We have corrected the prior interpretation in the local notes.
The archived submissions are unchanged. The reported 1.890%
gain was between different compilers. It cannot be attributed
to scheduling alone.

Compile the exact source of ready43 again as rg118z with CUDA
13.4.92, using the same options as the other eight builds.
All 31 device instruction streams in every schedule matched
that new control. No spills and no C751 warnings. All archived
headers and the AMX source also matched. Compare rg118z with
both ready43 and x101s and repeat the full-size comparison.

## Reanalysis of the saved results

The archived transfer manifests for the [310 W](columnworker.md) and [700
W](fastclock.md) comparisons agree on all three hashes. The CUDA 12.8.93
builds ready43 and r101stage use the older and newer sources respectively.
The CUDA 13.4.92 build x101s uses the same source as r101stage. Filter by
executable, match each input offset, length, seed and output checksum
across workers, and check that the second order in each pair is the
reverse of the first. Divide the sum of the two test rates by the sum of
the two control rates and subtract one. SE is the sample standard
deviation of these changes divided by the square root of the pair count.
All results are unofficial.

| GPU | Units | Worker | Reference | Change % | SE | Wins |
|---|---:|---|---|---:|---:|---:|
| NVL 310 W | 1013760 | r101stage | ready43 | +1.483 | 0.144 | 6/6 |
| NVL 310 W | 1013760 | x101s | r101stage | +0.112 | 0.095 | 4/6 |
| NVL 310 W | 4194304 | x101s | ready43 | +1.890 | 0.092 | 5/5 |
| SXM 700 W | 1013760 | r101stage | ready43 | −1.389 | 0.166 | 0/5 |
| SXM 700 W | 1013760 | x101s | r101stage | −0.202 | 0.026 | 0/5 |

The reversal between the two systems remains with the same compiler at
1,013,760 units. The full-size comparison still needs an independent
control with the same compiler on the same board. The systems differ in
more than their power limits.

## Host dispatch test

Compile the actual run_grids and layer_passes bodies with recording stubs,
using the [same test](longerbatches.md) and all bundle lengths. Track each
live slot with the originating grid and its stage. Verify that every next
write takes a free slot, the original grid owns each projection, the last
stage uses no activation output, and a partial or first bundle cannot
select the combined graph. Check the original HEAD branch independently
for stores to the output pointer. It only uses the partial array. Across
rg118a through h, 18,248,000 CPU cases passed, including 216 calls in
grouped layers across the two buffers. The original source compiled as
rg118z also passed.

The GPU test is pending. No timing, profile or GPU correctness result for
rg118a through h or rg118z is available yet. Keep them out of the
submitted solver.
