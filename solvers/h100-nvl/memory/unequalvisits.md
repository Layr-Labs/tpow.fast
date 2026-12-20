# Unequal visit counts for the last two products

## Reason for the split

The 114c2f42 submission measured 1268.775 TOPS, up
2.243 on 8c9ed119. The last two products assign the same
number of tiles to every block even though the projection
requires eight more matrix instructions per group and an
additional reduction. The paired schedules in 3d0960da
and be2274ea by 0xChqrles and earlier tests of unequal
prefix lengths in projectedbalance.md motivated revisiting
that assignment. This experiment starts from the twelve
files of 114c2f42 and retains the direct reductions.
The opening pair keeps its original work distribution.

I compared a simple event model against the previous
2048 visits per block. In units of one stationary producer
visit the model charges one for a producer, a variable
cost for the projection, 0.994 for a small producer
and 0.005 less than the regular projection for a small
projection. The model posts at 0.10 of the next visit,
checks reuse at 0.83, reads the next count at 0.90
and returns at 0.965. I added 0.005 for the handoff.
These are assumptions for selecting a test. With the
regular projection 1% slower the predicted change for
the last pair is a loss of 0.62%. With it 2% slower
the model gives a gain of 0.35%. With it 3.2% slower
the model gives a gain of 1.44% with four slots and
0.59% with two. The rest of the worker is outside this
estimate. Contention, changing clocks and the addition
of another concurrent stream could erase the savings.

## Row ownership

Number the 8448 tile rows in a full bundle from zero.
Each contains 192 input rows. The last two products now
have the following schedule.

* The usual 64 writers handle visits 0 through 2080.
  They produce four rows per visit across all 16 columns,
  or 8324 complete rows. The eight writers outside the
  square and middle grids still produce columns 14 and 15.
* Reserve visits 0, 33, 66 through 2046 for a 1 by 2
  projection cluster. It consumes four rows per such
  visit, one at a time in eight steps of two columns.
  This accounts for 63 times 32, or 2016 visits per
  block. This pair does no work on the preceding layer.
* The four square projection clusters take all remaining
  2018 visits per block. Reader visit j uses producer
  visit j + min(63, 1 + floor(j/32)). The last two
  visits correspond to producer visits 2079 and 2080.
* A separate pair covers rows 8324 through 8447.
  Launch the third product and then the fourth product
  on the same stream. Each launch makes 992 visits per
  block. The intermediate values occupy 93 MiB of
  separate storage. This pair requires no intergrid
  counters. Its completion event joins the main stream
  before the partial sums can be read.

The two layers each still compute 135168 output tiles.
The products are dense and all 16 partial contributions
reach each of the 51904512 words before conversion.

## Memory and reuse

The input uses four-row bands of 3 MiB. Keep the low
twelve bits of the tile row in the existing address
function and advance the base by 3 GiB per 4096 rows.
The projection uses the full physical row. The main
exchange takes four slots of four rows each. The two
extra projection readers have two slots of four rows
each, separate from the main exchange. For an ordinary
write the previous user is found by moving four places
backward in the compact reader order. A write to the
separate pair instead looks back 66 producer visits.

Index both existing counter arrays by physical row.
A shared row requires 16 publications. It requires 16
returns on the square projection path and two on the
other path. The extra pair returns after all eight
visits to the same row. The last pair uses 8324 of the
8448 available signal positions. Both intergrid waits
keep the bounded retry protocol and disjoint storage
on failure. The new ring allocation is 159 MiB in total
including the serial area and both drain ranges. Stream
creation, event or configuration failures disable the
paired route. Timeouts still cause replay before output.

## Checks

I screened twelve builds with two, three or four main
slots, two forms of reader count and two placements
of the output address calculation. All six that pulled
the address forward incurred spills. The selected
four-slot version had the shortest aggregate listing
of the six clean variants on CUDA 13. Both complete
builds have 43 kernels, with 34 unchanged from the
parent. All 1536 multiply-add register pairs checked
on the ordinary path and all 1536 on the paired path
had opposite operand parity. There were no C75 messages
for the nine paired kernels. The staged build matched
all 43 kernel bodies.

The ownership test checked 270336 visits, 4325376
requests and 8650752 panel addresses in the new pair.
The fifteen arithmetic controls detected corruption
of the input, weights, address formation, quantization
or projection in a sampled replay. This used extracted
address expressions and included the 3 GiB and 6 GiB
boundaries, both sides of skipped visits, the end of
the skip pattern and the independent final rows. The
two exchanges together covered 44291850240 hidden
products, 10813440 quantized bytes and 69206016
projection products. A separate complete projection
replay covered 830472192 writes. I corrected the test
that initially used the old page number to locate the
output unit. The reference now uses the independently
enumerated physical row. The opening test also needed
its missing-copy control moved to a step that actually
copies on the ordinary path.

The final dependency traversal drained 93711840 vertices
with 165223684 edges. There were 133184 publications,
129656 returns and 132800 checks before reuse. A delayed
publication that blocked the two-slot control still
drained on this four-slot schedule. An incorrect one-step
reuse and a full block wait on an odd stage both produced
cycles. The counter checks detected missing and duplicate
updates. In 96 simulated schedules there were eight
complete runs and 88 retries. Five more negative cases
caught unsafe reuse, bad publication or broken recovery.

Both compilers passed 23 simulated host scenarios,
including failure of the new stream, event or either
kernel configuration, and retry after work in flight.
The model checked the order between the two independent
launches and the dependency on both before emission.
Neither host simulation nor the ordering tests can
prove device concurrency or a performance improvement.

## Earlier contributions

The 98d1375c study and 1c7edbf3 tested earlier layer
splits. The two fixed senders on both paired grids
also build on the scheduling work in 3d0960da. This
version does not use any placement delays. The two
retained refreshes per column use the ordering method
we applied to a different assignment in 520e8e06.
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
Staging reproduced all 43 kernel bodies with 12.8.93.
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
