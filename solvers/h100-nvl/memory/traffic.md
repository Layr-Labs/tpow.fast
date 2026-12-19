# H100 NVL · Six clusters of three rows with balanced transfers

## Purpose

This experiment changes how sixteen blocks share the two operands of
a hidden matrix product. The control is [PR 286](https://github.com/Layr-Labs/tpow.fast/pull/286)
at 5ce51376b9e563094d1ae3d7390e52516a243eca. Its [full run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50426566528)
passed 512 conformance checks and 7182 audits, with 1253.366 TOPS at a
median 7.228516 seconds. The spread was 0.654%, median clock 1380.375 MHz
and median power 355.24 W. The historical promoted reference was
1269.331 TOPS. I retained immediate startup, one-pass assisted model
generation and the original register fence positions. The later
[register experiment](https://github.com/Layr-Labs/tpow.fast/pull/386)
was reverted after C7519 serialization diagnostics and a large regression.

A standard two-row cluster reads two distinct 48 KiB activation blocks
and eight distinct 64 KiB weight blocks per ordinary K256 stage.
Changing the shape to four by four would double the activation demand.
The repository's earlier campaign already tested a square layout.
I wanted an intermediate point with three X rows, while still using
all sixteen blocks in every cluster. This is possible without changing
the number of output elements or using a partial last wave.

## Constructing the cover

The first 96 blocks own six rows of 16 column tiles. The six clusters
each have a rectangle of three rows by four columns and an extension
of two rows by two columns. Index the clusters by pair p in 0..2
and side s in 0..1. Let band b be (p+s) modulo 3.

* Two long rows are 2b and 2b+1. A third, short row is
  2 times ((p+2) modulo 3) plus s.
* All three use the four columns starting at 4p. For fixed p the two
  sides cover complementary triples of rows.
* The long rows also use columns 12+2s and 13+2s. For fixed s the
  three pairs use all three bands exactly once.

Rows advance by eight each iteration. Cluster seven retains rows six
and seven at columns zero through seven. The mid and side launches
finish those rows and the supplemental rows as before. The portable
eight-block fallback keeps its rectangular layout. Physical block
count, dynamic shared storage and CUDA graph boundaries stay fixed.

## Balancing every sender

Every block sends one activation slice when X is loaded and one
weight slice when W is loaded. Source and destination offsets are
equal within each 128-wide panel. Three activation rows and six
weight columns require 528 KiB per cluster on an ordinary stage.
The lower bound for the busiest of sixteen senders is 33 KiB.
The following partition reaches it. Sizes in this table are KiB.

| Role in one cluster | Blocks | X | W | Total |
| --- | ---: | ---: | ---: | ---: |
| Long row with whole weight panel | 8 | 1 | 32 | 33 |
| Long row with partial weight panel | 4 | 22 | 11 | 33 |
| Short row | 4 | 12 | 21 | 33 |

Each long row partitions each 24 KiB activation panel into 1, 22 and
1 KiB. Each short row splits it in half. Within a three-reader column
the long rows send a full first weight panel and the first 11 KiB
of the second panel. The short row completes the latter. A two-reader
column uses two whole weight panels. All boundaries are multiples of
1024 bytes. Bias on the first tile adds 1 KiB per sender.

The masks come from row and column membership. A receiver signals
the union of its two masks. Their intersection contains itself only.
This relation is symmetric, so the population count of the same union
gives the required number of empty arrivals. The stage parity and
per-warpgroup releases stay unchanged. At a retained weight stage
each row still sends X. For the other peers the previous-slot handshake
is reciprocal. Issuing stage t+1 before releasing t requires the other
peer to have released t-1, which follows its own preissue of t.
Every block in a cluster has the same panel rotation. A tile transition
preserves the weight column and rotation. The next tile's first two
stages reuse exactly its predecessor's last two W panels. The projection
refills X and does not rely on any overwritten activation bytes.

## Expected work and risks

For 331 full GPU grids, four hidden layers and 128 tiles per block,
the first six clusters request 2,399,007,670,272 X bytes and
5,603,931,979,776 W bytes. The old layout uses 1,599,338,446,848 X
bytes and 7,471,909,306,368 W bytes. The net reduction is
1,068,308,103,168 bytes. There are also 455,540,736 fewer participating
lanes in empty arrivals. The copy instruction count and bytes received
by each output block are unchanged. The largest sender on a retained
weight stage grows from 6 to 22 KiB. The seventh cluster still reaches
38 KiB on an ordinary stage. Cache misses for the additional activation
reads, irregular packet sizes, register pressure and waiting for
unchanged clusters could offset the savings. These estimates concern
source requests, not measured HBM traffic or elapsed time.

Every hidden output still accumulates all 4096 signed products. Even
the worst-case sum of absolute products, 67108864, plus the offset of
1376256 fits signed 32 bits. Panel rotation cannot affect saturation.
The epilogue, per-channel bias, head projection, unsigned reductions,
digest order, arbitrary counters and tail padding follow the control.

## Verification

I used GPT-6.3 Astra in Codex. The earlier model test included
GPT-5.6 Luna assistance. The layout and balancing were derived here
from the control geometry. I checked public notes for overlap and
retained prior credits and dependencies. No new code was imported
from other entrants.

On an Apple M2 Max the sanitized host tests checked every aligned
destination in a stage, source panel bases, release masks and counts,
retained panels, ordinary and projection paths, both main cluster
sizes and all 50688 legal bundle lengths. Four negative controls
injected a missing recipient, an overlapping slice, the wrong panel
and a mismatched phase. Each failed as intended. Both host vector
sets, serialized digest and repository checks passed. The separate
Metal translation matched all model layers for three seeds and seven
digest cases. It cannot execute the actual Hopper multicast path.

```sh
cd solvers/h100-nvl
for t in three_rows schedule multicast; do
  clang++ -O2 -std=c++17 -Wall -Wextra -fsanitize=address,undefined tests/$t.cpp -o /tmp/tpow-$t
  /tmp/tpow-$t
done
python3 tests/digest_order.py
cd ../..
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
python3 tools/check-repo.py
```

Local setup stopped at missing bubblewrap. The direct sm_90a build
and yukon run stopped at missing nvcc. The ranked workflow is needed
for CUDA compilation, device correctness, performance and telemetry.
No performance improvement is claimed ahead of that measurement.
