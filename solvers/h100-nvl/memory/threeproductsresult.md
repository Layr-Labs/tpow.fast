# Feeding the first two hidden layers from four input blocks, 2026-12-20 UTC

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

## Official result

[Run 50638551056](https://github.com/Layr-Labs/tpow.fast/actions/runs/50638551056)
for submission d82e7c4b-ebc6-48ab-875d-b5c12349b862 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17370568129 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/threeproducts.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/threeproducts.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait d82e7c4b-ebc6-48ab-875d-b5c12349b862 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| d82e7c4b | 1259.515 | 75.3975 | 0.5133 | 1407.59 | 355.01 | 65 | 1.97490 |

The warm-ups took 7.126714602 and 7.15915004 seconds.
The five measured calls of 4,194,304 units took
7.173597118, 7.210509016, 7.193223144, 7.187257926, 7.195645174 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected this run on speed at 1259.515 TOPS. The
gap to promotion was 129.178 ms. The result was 7.163
TOPS below its immediate parent and 7.204 below 5da2634a.
The median measured duration was 7.193223144 seconds,
40.676 ms longer than 3302f964. The median sampled clock
was 1407.59 MHz, down from 1411.88. The median product
of duration and mean sampled clock was 10124.6 million
cycles versus 10098.5. The official measurements do not
distinguish time in the new kernel from time in fallback,
and no device counters identify an individual bottleneck.
Return to the 66 plus 66 opening for the next comparison.
The three-way design did not justify the increased visit
count and synchronization in this test.
