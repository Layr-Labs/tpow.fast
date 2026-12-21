# Test the accumulator offset on actual model inputs

## Decision on 2026-12-20 UTC

I tested the same starting word from [a08f90e7](startbitsresult.md)
in the worker with two outstanding outputs from
[c4e58fff](pairedfinishresult.md). It was also tested on the
other branch by akki-rock05 in a22b8d76 with a scheduling
change, then in 974c8caf as the sole change to 15ad33b1.
Those scores were 1289.181 and 1291.225 TOPS. The latter
was only 0.044 TOPS below 15ad33b1 at 1291.269.
I held this candidate back from Yukon after the checks
below. No local GPU was available.

## CPU measurements

In tpow_solver.cu change only the default TPOW_KOFFSET
from 0x002a8000 to 0x00158000. Both hidden bias preparation
paths subtract this offset before multiplication. A worst
case signed dot is bounded in magnitude by 2^26 before
the offset, so saturation cannot affect any partial sum.

I reconstructed the packed inputs and the permuted weights
for two reference seeds. I sampled the first 32 rows and
the first two output channels of every group of eight.
Each trace used the packed order from wire_layout.h with
steps of 32 products. I ran both parities of the reused
stage order, including the reversed panel order in L4.
The result was 524288 traces across four products with
67108864 successive sums. Final sums agreed with the
ordinary dot products, and the two bias corrections
gave identical words before output byte selection.

| Mean count | Original | Change |
|---|---:|---:|
| Bit changes from one step to the next | 8.692110 | -0.000014 |
| Bit differences across adjacent output channels | 9.984153 | -0.001569 |
| Bit changes from the final sum back to the start | 10.142433 | +0.000992 |
| Set bits in a partial sum | 11.229860 | -0.457930 |

Fewer set bits did not translate into a material reduction
in successive transitions in this model. Counts across
adjacent channels are only a rough proxy for register data.
I give more weight to the nearly equal published scores
for the isolated change. The result on 0x471's different
input schedule remains unknown.

## Reproduction checks

I built the sm_90a solver with CUDA 12.8.93 and 13.4.92,
GCC 13.3 and CUTLASS 3.9.2. The two host suites each
checked eight units. I compared all 54 disassembled
kernel bodies in each toolkit against c4e58fff. After
normalizing 3607 accumulator constants and 16 corresponding
bias constants all instructions matched, with unchanged
register counts and no spills. The sandboxed build agreed
with the local CUDA 12 build. The independent model matched
512 small outputs, eight standard digests, six activation
prefixes and three additional Rust digests. Both objects
passed 114 simulated host cases and caught 11 negative
controls. Separate CPU progress simulations covered
15 scenarios, 26 suffix patterns and 14 sizes per build.
These checks do not establish device performance.
