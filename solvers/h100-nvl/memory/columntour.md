# Complete the four column groups of a tail row together

## Question

How much of the activation input is fetched again because
a reader returns to the row late? The four final side ranks
collectively own 32 complete rows of tiles. The original
schedule gives each of the four ranks a fixed column for
32 consecutive visits. For each of four phases, the group
processes a quarter of every row. It reverses direction on
the next phase. The longest interval between two visits
to a row is 63. Change the order so that all 16 columns
are covered in four consecutive visits, including the
projection worker. This tests whether energy saved by a
shorter input lifetime can compensate for additional
weight transfers. My hypothesis is up to a few tenths of
a percent on the full run if the original reads went
back to HBM.

The parent is f135229d, 1261.065 TOPS. I reverted the
nonsaturating instruction flag from fc0f3063 at 1260.100,
the single early bias vector from fa9c4af0 at 1260.799,
and the separate one-peer issue procedure of ca0f92e9
at 1258.851. None demonstrated an improvement relative
to the control. The new comparison keeps the existing
two-party gates and the complete hidden calculation.

## Request model

The 26dce282 study by 0xChqrles called attention to the
relative progress of readers of the same input. I modelled
all the ordinary product requests at 4 KiB granularity
and swept different relative rates. The model includes
input data, weight data and output writes in a fully
associative cache. It treats eviction hints as a strict
priority order and uses least recent access within each
class. I also ran a single-priority comparison. These
are coarse estimates and do not capture set conflicts,
physical partitions, bias costs or the time to service
the extra requests.

The repeated reads from the last four ranks occur even
with equal rates. A tile row is 192 by 4096 bytes. Seeing
the 32 rows once for each of the four quarters therefore
gives 72 MiB more traffic if the three repeats miss.
In a run with a spread of two visits per 128 and a 48
MiB capacity, the mean modelled input and repeated
weight misses fell by about 70 MiB per grid over six
draws. At 24 MiB capacity the difference was about 33
MiB. See tailrows.md for all four capacities and the
limitations of this method. I tested row spans of 1, 2,
4, 8, 16 and 32 with either fresh or retained activations
at the turns. I chose the single-row traversal with fresh
activations on each full request.

## Invariants

Only the full side pair code in schedule.cuh is affected.
The first eight ranks still cover columns 14 and 15 on
four of the standard rows. For a rank b from 8 to 11,
visit i assigns row 1024 + floor(i/4). Let p be i modulo
four, reflected to 3 - p on odd rows. The assigned column
is 4 p + b - 8. This is a bijection from the 512 visits
of the four ranks to 32 times 16 positions. Each adjacent
pair still uses the two halves of its common input and
a private fresh weight unless the prior column survives.
The output offset is calculated from this same tile.

On a row change keep the two previous weight slots.
Within a row the column changes, both slots are refilled,
and the new bias bank has the other parity. A fresh
bias is included in transaction 2 of each column change
and on the first visit. The activation transfer runs
in both slots even at a column change. That rule also
handles the storage previously used by the projection.
It gives both ranks an explicit incoming transfer
on every step. The ordinary and projected side paths
each request 46872 X or W copies per grid. Each asks
for 46.5 MiB more W data than the control. Additional
bias and W5 work is counted in tailrows.md.

## Verification

I compiled 72 pairs of side kernels as part of this
study. In the complete CUDA 13.4.92 builds, the ordinary
four-step loop fell from 574 instructions to 520 and
the projection loop from 590 to 581. Both compilers
preserved all 32 unrelated kernel bodies exactly.

A CPU test applied both traversal orders of the K halves
to three sample rows of each of the 32 tail tiles. All
393216 byte results per mode and the 3072 projected sums
matched direct products. The projection version first
checked every offset in the 131072-byte W5 layout.
It caught ten intentional errors. Two event graphs
checked 49104 reuse relations each, the exact arrival of
the biases before use, and prior retirement on reuse of
a bank. Six negative controls caught cycles and missing
edges. The separate full and partial request replay
covered 64438272 requests in 8960 layouts.

## Credits and unchanged work

The new order follows a request-distance study motivated
by 26dce282. The original side pair schedule and all
main paths come from f135229d on this account. The
c6783d7c result by AbdelStark motivated the separate
saturation test, which was left out here.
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

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 34 kernel bodies with 12.8.93.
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
