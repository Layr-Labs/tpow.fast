# Run ten complete pages per paired exchange

## What the public runs suggest

The starting point is [da6f8092](https://github.com/Layr-Labs/tpow.fast/actions/runs/50669818495)
on this account. It kept the model join and put the first
full input through the ordinary pair followed by the pair
with projection. It reached 1274.045 TOPS. Its parent
ce010fd7 reached 1272.942 TOPS. The measured difference
is small enough to include run variation. Antigravity's
0946b140 reached 1277.010 TOPS and covered a wider range
of input lengths. I want to test how far a modest change
to the existing full path goes while keeping the bounded
wait protocol and the shorter independent grids.

The existing page is 12,672 units. A long call of 4,194,304
units contains 330 complete pages and 12,544 more units.
Grouping by eight leaves two complete pages outside the
exchanges. Grouping by ten allows 33 full bundles in place
of 41. This also amortizes the launches, graph boundaries
and drains over more iterations. Possible costs are a
longer interval to the first emission and a larger working
set for the digest. The final partial bundle still uses
the independent grids. The same scheduler and valid-count
checks apply throughout the domain. The full-bundle
constants are independent of the seed, origin and call.

## Exact layout

Ten pages contain 2,027,520 logical activation rows. The
first bank has an extra page for rolling the independent
layers and the model workspace. The second bank uses ten
pages. Each 792 MiB page has 1,056 tiles of 192 rows across
all 4,096 columns. The two ranges inside a pair cover all output rows.

* 64 stationary blocks per product visit 2,561 times. They
  cover 10,244 complete tile rows, four per visit.
* Two sweeping blocks per product make 2,528 visits, eight
  per tile row. They cover the remaining 316 tile rows.

The sum is 10,560 tile rows and 168,960 output tiles per
product. The high address moves in windows of 4,096 tile
rows. The low offset spans at most 3 GiB. Keep the 64-bit
embed offset and the window base calculation. The short
exchange still occupies 33 MiB including the two retry
areas. Its reuse distance, assigned publishers, independent
thread 128 input return and fixed writer check all carry
over without changes. The ordering comes through 66d5e713,
69e0378f and 79f96615. The direct projection from 114c2f42,
the fixed senders from 8c9ed119 and the paired approach in
3d0960da remain in use. Both pairs join on the main stream.
A retry flag covers the complete bundle in a slot.

The partial buffer uses 126,720 times 2,048 bytes, or
247.5 MiB. Its digest grid has 990 blocks at full extent.
There are still two host slots. When the VNNI suffix is
available, its upper bound of 8,192 units is below the
12,544-unit remainder in the example. For a different
host backend or length the decision can change. Truncate
only the independent tail to the reported valid length.
The device continues to handle all rows in a paired bundle.

## Verification before ranking

I changed two constants, the assertion on tile count and
related comments. I also corrected two stale comments on
buffer sizes before staging. The direct parent's device
code is identical in 34 of 41 bodies under each compiler.
The seven paired variants see the new iteration counts
and high offsets. Register limits, paired arrival parity
and the startup value used by the five ordinary paths were
checked separately.

* The embedding replay enumerated all 519,045,120 vector
  stores for each of the 42-pair and 66-pair launches.
  Of these 250,609,664 per launch start above or at 4 GiB.
  A separate scalar formula and the reader addressing
  agreed through the final byte of the 8,304,721,920-byte
  bank. Five broken addressing variants were detected.
* The four-product coordinate check visited 675,840 tiles
  and 10,813,440 K steps. It checked the 35 placements,
  65,800 peer relationships, 1,341,688 retained panel
  pairs, 42,240 counters and 320 slot owners. It rejected
  twelve injected defects. A second check tracked
  1,038,090,240 scalar contributions to 64,880,640 words.
  The panel and readback check covered 2,560 descriptors,
  2,621,440 projection bytes and 142,989,824 ordered loads
  at twelve lengths. The latter two tests rejected five
  and eight defects respectively.
* The dependency graphs each contained 129,833,088 nodes.
  Their 222,101,980 and 223,120,156 edges had no cycles
  or unmatched dependencies. In each graph 164,536 posts
  and returns include startup and drain. A queue simulation
  ran 196,878,058 steps in 1,080 traces including 1,050
  recoveries. Six altered queue variants were detected.
* An arithmetic replay sampled both products in each pair,
  both sides of the window boundaries and the last visits.
  It compared 86,771,761,152 signed hidden products,
  21,184,512 quantized bytes, 169,476,096 projection
  products and 41,376 outputs with independent calculations.
  It caught fifteen deliberately altered implementations.
* The host launch tests used the compiled host code from
  both toolchains under UBSan with simulated CUDA operations.
  The first draft lacked an independent full grid on the
  success path. I added calls of 12,672 and 12,673 units.
  The revised 19 cases and five negative controls cover
  direct execution, graphs, ordered recovery, disabled
  pairing and errors. The nominal nine-call run emitted
  5,233,812 units with 41 paired and eight serial bundles.
  Simulated CPU completion at different rates exercised
  4,680 additional trials per compiler over 13 lengths with
  both suffix backends. These checks cover launch counts,
  tail ranges and order. Device execution remains the
  decisive test for memory visibility and actual time.

## Earlier contributions

The rolling activation pages follow 6c767729.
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
