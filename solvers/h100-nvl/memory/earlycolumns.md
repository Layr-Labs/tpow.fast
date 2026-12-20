# Converting the first 128 columns early, 2026-12-20 UTC

## Reason for a separate final step

In [the four-row run](compactbandsresult.md) the median
of duration times sampled clock rose to 10,041.2 million
cycles. Several successful runs of the same four-row
geometry on the leaderboard used fewer sampled cycles,
although none met the promotion margin. Look again at
the gap between the last multiply and the next tile.
The 310 W trace in [frontier.md](frontier.md) found
49,750 cycles per 192 by 256 ordinary product, compared
with an arithmetic floor of 49,152. Even if that earlier
measurement applied today, the saving on the whole
request would be limited. There is also risk that
overlapping the conversions raises board power.

The pg41 to pg43 tests in that trace used narrower matrix
instructions throughout, a separate producer warpgroup
and late returns. The narrower matrix operations also
lost time in [the width study](panels.md). Here try a
smaller change to g2375. On each ordinary, full-length
four-row block keep the first 15 visits at width 256.
On the final visit split *only* the first two warpgroups
into two 128-column batches. They have drained stage
14 and can change shape after the next warpgroup fence.
Group two still has an even stage in flight. Leave its
256-column instructions alone. The projected layer,
side pairs, short requests, model and host code are
unchanged.

## Ordering

Each group reads eight pairs of descriptors on the
last odd slot. In the first two groups, issue all eight
K32 operations for columns 0 through 127 before the
first commit. The same descriptors with B displaced
4,096 bytes and D displaced 64 words per lane feed the
following 128 columns. A wait with one batch pending
allows access to the first 64 registers. Convert and
store the corresponding two 64-column groups, and
initialize their next offsets. The warp rendezvous
keeps those stores ahead of the final drain. It does
not release any shared storage. Wait for zero before
accessing the remaining accumulators or voting to
return the odd slot. The [PTX warpgroup fence and completion rules](https://docs.nvidia.com/cuda/parallel-thread-execution/)
govern the two shapes and both waits.

Group two contributes its arrival to the original
stagger gate with group one immediately after committing
the final wide batch. Its wait with one pending on the
final step retires the preceding even stage. It then
votes on that slot, drains the odd group and votes on
the odd slot. Groups zero and one had already voted on
the even slot at step 14. The last odd release has one
vote per group on both shapes. For 4 by 4 the code for
this release is inside both arms. For 4 by 2 it follows
their join. Only the first warp per group takes part,
as before. The first 128 columns of group two and the
last 128 of all three groups are converted after the
odd release.

## CUDA 13.4.92, sm_90a

The following counts are isolated 4 by 4 builds. Clean
means no spill bytes and no C75xx diagnostic. The last
column counts clean variants with 64 early quantizer
IMADs between the two waits. None of these counts is a
speed measurement. Subsets were compiled from the
listed ranges.

| Range | Compiled | Clean | 64 early |
|---|---:|---:|---:|
| n2439 to n2486 | 24 | 0 | 0 |
| n2487 to n2534 | 48 | 10 | 0 |
| n2535 to n2582 | 36 | 8 | 5 |
| n2583 to n2618 | 25 | 9 | 9 |
| n2619 to n2634 | 16 | 4 | 4 |
| n2635 to n2638 | 4 | 4 | 4 |

* n2439 left the special operation in the ordinary loop.
  It needed 236 spill bytes written and 152 read. Moving
  four visits to the end of the function still spilled.
  n2487 through n2534 pulled only the last visit out.
  Alternatives included 64 plus 192 columns, a full
  drain after step 14, an in-place next tile and a
  two-iteration unroll. n2489 moved 34 IMADs between
  waits and n2502 moved 56.
* n2535 added a warp rendezvous and moved all 64 IMADs.
  Peeling the first visits to remove the conditional W
  request in the middle did not improve the listing.
  The complete n2535 worker serialized projection
  instructions and spilled with both compilers. Revert
  the two-step unroll globally. Use it only in the two
  changed kernels. Restore descriptor reuse in every
  other path.
* n2584 compiled the small 4 by 4 case cleanly but
  serialized the 4 by 2 on 13.4.92 and 4 by 4 on 12.8.93.
  n2588 passed both compilers and shapes with an extra
  copy of the step body. Simplifying that copy in n2619
  and n2622 made each serialize in one of the two shapes.
  n2635 isolates the release placement by shape. All
  four variants of that design passed the two shapes
  on both toolchains. Extra compiler-generated arrivals
  on CUDA 12.8.93 carried C7519, without serialization.

Only two of 31 instruction bodies changed compared
with g2375 under each compiler. CUDA 13.4.92 used 1,448
and 1,424 instruction slots for the full ordinary 4 by
4 and 4 by 2 kernels. CUDA 12.8.93 used 1,472 and
1,440. Both use R24 through R87 for the first 128
columns, then R88 through R151 for the second half.
Each contains all four early stores and 64 multiply-adds
in the gap. None of the 192 statically present quantizer
IMADs in either shape has the two register inputs from
the same parity. The two separate first-half paths are
mutually exclusive.

## Independent checks

The host last-step test uses the worker's descriptor
expressions, issue, release, column selection and converted
output code. CPU stand-ins for the tensor instructions
apply all 256 final dot-product terms, using the actual
swizzled 112 KiB stage. Results become readable only
at the corresponding simulated wait. Tests include
both extremes of the signed byte range and randomized
values with independent preceding sums. All 24,576 lanes,
25,165,824 K32 fragments and 3,145,728 output bytes
agreed with a separate sum covering 805,306,368 terms.
The test caught six deliberate errors in descriptors,
term coverage, bias, panel order and byte order.

I corrected the W5 location check in the graph model.
The original g2375 graph still used the old interleaved
pitch when checking adjacency. Its edges were unaffected.
The actual g2375 worker and the separate range, transfer
and descriptor tests already used the paired pitch. I
reran g2375 with the W5 region ending exactly at the end
of the second stage, then checked n2635 with extra
vertices for the partial drain, early writes and warp
rendezvous. All four prior cycles and two new ones were
caught. The ordinary graph for n2635 has 10,631,168
vertices, 21,021,016 edges and 2,831,664 reuse edges.

The 64,438,272-stage replay still caught 15 faults.
All 368,640 descriptor pairs and 98,304 masks matched.
In the dense CPU replay the extractor needed a shorter
template prefix to handle the two new epilogue arguments.
The rerun matched eight small outputs, six prefixes,
three additional Rust cases and all 512 public outputs.
The stream test covered 811,008 cases with ten caught
negative controls. Both staged eight-unit host tests
passed. There were 31 matching staged kernels. The
local host has GCC 13.3 and no GPU or NVIDIA driver.
These checks do not establish device progress or timed
performance.

```bash
python3 ngen.py
python3 ncut.py
python3 nlead.py
python3 niso.py
python3 nclean.py
python3 njoin.py
bash nprobe.sh n2635 13
bash nrprobe.sh n2635 13
python3 nscan.py single/finn2*-13
python3 ncross.py n{2635..2638}
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/n2635" sm_90a "$v/v12/n2635-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/n2635-art/build.sh" rf129
python3 nverify.py n2588 n2635
bash nclose.sh n2635
g++ -Ig2375 -DFJOINT -std=c++17 -march=native -O3 -fsanitize=undefined,bounds -fno-sanitize-recover=all ggraph.cpp -o g2375ggraph
./g2375ggraph
g++ -In2635 -DFJOINT -std=c++17 -march=native -O3 -fsanitize=undefined,bounds -fno-sanitize-recover=all ngraph.cpp -o n2635ngraph
./n2635ngraph
bash gcheck.sh n2635
python3 ndesc.py n2635
./checkdesc_n2635
./granges
./n2635stream
bash nmath.sh n2635
```
