# Fitting seven complete tile rows into a cooperative grid

## Decision and comparison

I am testing double buffering between the first two
4096-wide products. An earlier submission on this account,
1c7edbf3, split the 112 main blocks evenly across the
two layers. That lost throughput on H100 NVL and needed
some clusters to keep changing columns. The batchpair.md
study switched all groups together over four or more
visits per layer. Its short intermediate needed 21 MiB.
The fully independent four-row experiment in quarterturn.md
also changed weights often and had high measured traffic.
The new approach keeps a fixed column for every block and
switches between layers after just two visits. See
sevenrows.md for the partition, the prior comparisons,
the offline search and the numerical checks.

The four-row parent 3f595331 scored 1257.295 TOPS under
the ranked H100 NVL contract. I kept all 31 of its device
kernel bodies, confirmed by comparing the instruction
words on two separate toolchains. The input split of
daebd149 reached 1255.924 TOPS and is not carried into
this test. The changes here are two additional kernels,
a constant table of 112 work assignments, the cooperative
dispatch and the page lifetime across two layers.
The unpaired path remains available for any bundle with
less than a full set of pages, or if the cooperative
configuration or graph capture is unavailable.

## Allocation

A 192 by 256 output tile is one block visit. Use seven
groups of sixteen blocks to cover seven rows of tiles
and all sixteen columns of the current output. All
112 blocks stay on their original output columns across
both layers. Each full column consists of four rows of
tiles in one group and the complementary three rows in
a second group. Fixing every group to a 4 by 4 rectangle
would leave holes. Instead use three squares and four
other groups, each owning five columns. In a group of
five columns one has four ranks and the others have
three ranks each. Three of these groups touch four
rows and one touches five. Each row in its group
has at least two blocks so both X planes can be sent
with one request per sender. The recipient masks are
physical ranks relative to the cluster.

An offline constraint solver picked valid groups then
split the bytes. A fresh step has a fixed total of 48 KiB
of input for each distinct row within a cluster and 64 KiB
of weights for each distinct column, before multicast.
Partition each of the 24 KiB activation planes on
KiB boundaries and lay out the 64 KiB contiguous segment
of weights in the same units. The resulting fresh
X plus W contributions per rank are 28 KiB in each
square, 32 KiB in the three four-row nonsquare groups
and 35 KiB in the five-row group. Within each physical
cluster all ranks have equal fresh traffic. Every
destination assembles exactly 112 KiB or, when using
the two retained weights, exactly 48 KiB of fresh
activation data. Both biases are loaded at startup.
The constant array is part of the submitted source.

## Time order, reuse and pressure

Visit zero writes seven rows to a padded intermediate
strip. Visit one does the same on another strip. Visits
two and three read the results of zero and one,
respectively. Repeat this four-visit sequence 64 times. The
combined output occupies 14 times 192 times 4096 bytes
of active data in the main grid. One row of padding
per strip lets the addressing always advance by an
integral number of the parent's 768-row activation
bands. The two 16 MiB weight matrices and 10.5 MiB
of active intermediate values can in principle coexist
in L2, though the other traffic and the distribution
between cache partitions could prevent it.

Within either layer, the second visit takes the final
two weight slots from the previous visit. The difference
in the two K orders is an XOR by 14 on the 16 step
numbers. This happens for every rank. At the change of
layers both weights are replaced. There is a possible
performance loss here because the independent worker
can retain two steps on almost every visit. The new
worker also has 29 activation groups and 32 weight
groups across the main grid. The separate side strip
and the issue cost of the new addressing may matter.
The official end-to-end time is the relevant test.

## Visibility and forward progress

One 32-bit counter per tile row per visit is cleared
before the grid. Adjacent words of interest are 128
bytes apart. The three warpgroups in a block first
retire the final WGMMA operations and issue the eight
16-byte output stores per lane. A CTA barrier precedes
one GPU-scope release increment. From the third visit onward,
before starting visit i, the elected issuer waits for the
16 blocks of this row to complete visit i minus two.
It uses a GPU-scope acquire and a global async proxy
fence before issuing the next TMA request. This protects
both the handoff of writes to reads and the return
from the final reads to the next overwrite. Each
counter is used for only one published row in the grid.

There is one stage of lookahead in the inner loop.
In particular the first load of visit i is scheduled
before the final compute step of visit i minus one.
Requiring a publication from that same incomplete
visit would introduce a cycle. The event check covered
10,237,696 nodes and 20,305,372 edges, including each
publication, the next request, multicast completions,
two-slot returns and final output rendezvous. Six
deliberate cycles all failed. The cooperative main grid
is gated on occupancy for seven clusters. It has no
waiting dependency on any external grid.

The remaining twenty blocks run two independent passes
on one side stream. Sixteen take the eighth row in
each strip of eight. Four traverse the final 32 rows
four times each. No side address can overlap an active
cooperative row. The next page waits on this side
stream and the main stream together. The paired page
writes to the free page immediately preceding its input
in the ring. The next ordinary layer therefore starts
one position behind the original input. The traditional
projection and digest address each page by its original
logical number. The clock model covered 2,433,024
schedules and 6,488,192 paired pages. An independent
CPU exercise of the extracted final stores compared
66,060,288 bytes and checked 528,482,304 decoded bytes
at the next stage. Fifteen address errors and six
additional placement and bias errors all failed.

## Credits and unchanged work

The 1c7edbf3 experiment on this account supplied the
cooperative fallback, counter protocol and side sweep.
The four-row results from ce089314 and f70e021d
motivated the hidden configuration we kept. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
public comparisons above, cdd72e2a, 7893d8de and f88881c6.
The fixed order of whole clusters follows the prior
measurements in panels.md and placement.md. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The signed half-panel input retains the two ranges
studied in our s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 33 kernel bodies with 12.8.93.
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

The original input values, dense product results, quantizers,
host assistance, cryptographic functions and ordered digests
are preserved.
