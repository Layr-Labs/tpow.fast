# Feeding the first two hidden layers from four input blocks

## Motivation from submitted designs

I started from all twelve files in 3302f964. The 1266.678
TOPS result there and 1266.719 in 5da2634a were effectively
tied. Combining their handoff changes in 1f032cdc reached
1263.088 with a wider spread. The 1276.167 TOPS leader,
3d0960da by 0xChqrles, motivated keeping successive layers
in flight on different groups of blocks. Here I test adding
a third layer to the opening exchange. The second exchange
still uses the two groups of 66 from ba884d06 and the
reader timing and projection grouping from 3302f964.

The earlier 1c7edbf3 and 98d1375c experiments left some
blocks out of each exchange. The ring in bedcf080 filled
the device with both complete and supplemental rows. In
70d0887d the four blocks preparing input had to supply 128
blocks doing just the first hidden product, and half the
input was prepared up front. That worker reached 1211.664
TOPS. This time there are 64 blocks working on that product
and 64 more working on the next one.

The cost is explicit. The first two hidden products use
2112 visits on each of 64 blocks, an increase of 3.125
percent from the 2048 visits on each of 66 blocks. Each
product still covers 135168 tiles. The opportunity is to
avoid writing and rereading most of a large input bank
with long reuse distances. Only a short prefix precedes
the exchange. The actual cache hit rate and timing depend
on the device.

## Interleave a prefix with the new input

An eight-page bundle holds 2112 bands of 768 rows and 4096
bytes per row. The original input kernel first produces 264
bands. The new flow_feed.cuh kernel generates the remaining
1848 in order. For every seven bands from the new kernel
the readers then use one from the prefix. For visit i the
source band is floor(i / 8) at the end of each group of
eight, and 264 + i - floor(i / 8) elsewhere. This covers
all rows exactly once. The second hidden product writes the
corresponding complete band back to its original logical
position with a size_t base before adding any 32-bit tile
offset. This distinction matters beyond 4 GiB.

The first 112 blocks have four square producer clusters
and three square reader clusters. The middle eight and
side eight supply the reader columns 12 through 15. The
last four blocks make the input. They use the existing
fourth stream and its own completion event. The previous
launch-completion events still only order dispatch.
The host joins all four grids before resetting counters.
Preparation disables this path if the resources or graph
capture are unavailable.

Each pair of input blocks walks alternate 128-row tiles.
The two pairs write six tiles every three iterations.
Each block keeps the same eight 256-column weight panels,
two computation groups, the four shared input slots and
the input issuing group in embed_panel_v4.cuh. Both blocks
see the full 64 input bytes for every row. Only the
destination base, progress tracking and bounds on the
row walk differ from the original. Input word selection,
all matrix operations, weight ordering and quantization
are unchanged.

## Keep both exchanges safe

Two 3 MiB slots follow the prefix. All eight groups
writing a band publish once each, after the last of their
three sets of stores and a 128-thread barrier. A reader
acquires all eight releases and fences before requesting
the band through the asynchronous proxy. The next check
is at step 14, after issuing the current last transfer.
The elected issuer observes its final arrival at step 15,
then returns the row and starts step zero of its next
visit. The input writer waits for 64 such returns before
reusing a slot. The separate shared input slots keep their
own retirement conditions.

The other intermediate in this exchange has two sets
of four 192-row tiles. Each row has sixteen blocks with
three writing groups per block. The second hidden product
checks 48 releases before reading and returns sixteen
acknowledgments per row. Its reader check is at step 13.
Both sets of counters are unique per logical handoff.

All waits between grids are bounded. On a missed reuse
the input writer group switches permanently to a separate
drain area per slot with disjoint rows and columns per
writer. If an input band cannot be acquired, its reader
uses initialized zeros. A subsequent band is checked on
its own. Earlier failure still invalidates the entire
bundle. The older writer and reader areas for hidden
products remain separate. The host checks a sticky retry
word per pending slot after the streams join. Failure
disables this mode, repeats the entire bundle using the
ordinary schedule and emits only the replacement result.
Initial and short bundles take the original path directly.

## Checks and limitations

* Both builds retained 38 of the previous 41 kernel
  bodies byte for byte. The three opening grids changed
  and a fourth was added. The new input kernel uses 168
  registers and retains four static tensor instructions,
  16 shared loads and eight vector stores. It and the
  original input kernel each pass all 128 source parity
  tests. These also passed for 1536 multiply and add
  instructions on the ordinary path and 1152 on the
  exchange paths. CUDA 12 retains two compiler-inserted
  warpgroup arrivals on projection kernels. CUDA 13 shows
  none there.
* A CPU address check extracted the new producer indices,
  output bases and reader switch from the headers. It
  checked 2838528 input word blocks and all 363331584
  sixteen-byte stores of the streamed input, with complete
  band coverage. It forced 118272 missed acquires and
  checked 8646656 reader transfers including the next
  band after a miss. Seven damaged variants failed.
  The four-layer coordinate replay checked 540672 tiles,
  8650752 steps and 35 cluster permutations.
* The opening dependency graph drained 91030896 vertices
  with 168210196 edges. Forcing a single input slot
  blocked 1357887 vertices on a 32-visit control. The
  next band cannot arrive if the previous one must be
  returned first. The second graph drained 90849792
  vertices and 168016568 edges with the projection loads
  in [the edge correction](projectionedges.md).
  Two uneven scheduling tests passed 102 and 180
  traces with 89 and 175 retries respectively. These
  models check ordering given the stated dependencies.
  The device can still serialize grids.
* A separate packed signed product replay checked 100
  opening visits, including both sides of page and
  prefix boundaries. It compared 314572800 input products
  and 66840428544 hidden products with direct arithmetic,
  then matched 25344 projection outputs. My first sampling
  loop skipped visits without preserving parity. That
  selected stale weights at visit 23. The corrected test
  inserted the necessary intervening visits and kept the
  old sampling error among eighteen detected faults. The
  device loop executes every visit in order. A separate
  check followed all 830472192 writes to the partial sums.
* The host code linked to a CPU model of CUDA passed 20
  scenarios per compiler. These checked allocation ranges,
  vector clocks for both forks and joins, capture failures,
  input kernel unavailability, overlapping pending retries
  and emission order for 5005715 logical units per scenario.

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
Staging reproduced all 42 kernel bodies with 12.8.93.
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
