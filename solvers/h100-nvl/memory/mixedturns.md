# Longer layers before a short projection, 2026-12-19 UTC

The experiments reported in 8b4068ac by 0xChqrles and
fab8bf08 compare the cost of more launches with that of a
larger projection buffer. Try choosing the two lengths
independently. The working expectation was a small benefit
of 0.1 to 0.3% if amortizing cluster setup paid for a
larger activation ring. Long grids may also suffer more
from clock variation across the slowest clusters.

## Implementation and costs

Both start at [z827](sideturns.md). Each logical page
contains 12,672 units, or 792 MiB of activations. One bundle
has eight logical pages. a878 combines two pages at a time
for the first three products. a879 combines four. Projection
still takes one page at a time to keep the current set of
32-bit partial sums at 24.75 MiB. The same side and cluster
geometry applies throughout. A full grid launches two
cluster kernels and one side kernel.

| Version | Ordinary turns | Projection turns | Grids per full bundle | Ring capacity in MiB |
|---|---:|---:|---:|---:|
| z827 | 128 | 128 | 32 | 7,128 |
| a878 | 256 | 128 | 20 | 7,920 |
| a879 | 512 | 128 | 14 | 9,504 |

Let P be the number of logical pages in this bundle and A
the number combined at a time. Allocate space for the full
bundle plus A spare pages. Rotate ceil(P/A) + 1 groups of A
pages. Product j reads group g - j modulo that ring, with
zero-based j, and writes the preceding slot. Iteration g
leaves its input available as the destination of g + 1.
The last product reads each original page in order from its
new group, preserving intra-group offsets. Clear, embedding,
copy, model and output dependencies remain in place. The
first spare page still provides scratch before the first
product. In the largest ordinary grid each activation at a
relative byte offset below 3,321,888,768 is addressable with
an unsigned 32-bit offset. Ring and bundle addressing use
wider arithmetic.

## Checks

Scratch commands in addition to the repository build for
sm_90a and the CUDA 13.4.92 worker rebuild.

```sh
python3 agen.py
python3 acover.py
for a in a878 a879
do
    bash acover.sh "$a"
    bash astream.sh "$a"
    bash hmath.sh "$a"
    python3 kpark.py "$a" z827
done
```

- Transfer and address replay with tags above all slot
  offsets checked 173,752,320 and 589,479,936 requests,
  respectively. Both visit all 16,777,216 weight bytes.
  Every positive turn count through the corresponding
  maximum is included. The empty-barrier check found a
  direct or reverse synchronization path for all
  1,070,618,656 and 3,638,384,672 cases, respectively.
- The host harness compiles the dispatch logic with
  undefined behavior and bounds checks. For each version
  it exercised 202,752 schedules with 608,256 bundles and
  101,377 captured graph paths. Grid counts were
  8,921,088 and 6,488,064. Each of three controls with a
  missing wait failed in each version.
- Each passed eight standard digests, six prefix checks,
  three extra comparisons with the Rust implementation and
  512 dense CPU comparisons. These do not execute device
  instructions.
- Four of 22 native kernels differ from z827 on both
  toolchains. Three are ordinary full grids. The fourth is
  the side projection where the turn calculation takes a
  length. No spills and no equal-parity register sources
  among 1,824 checked quantization multiply-adds. The
  13.4 side projection loop grows from 547 to 554 slots.
  Main 2 by 8 loops count 461 ordinary and 529 projection
  slots in both versions.

Retain a878 for a potential hardware comparison. a879 uses
1,584 MiB more for six fewer grids. Neither version has an
official measurement. The ring numbers exclude weights,
partial sums, digest queues and other buffers.
