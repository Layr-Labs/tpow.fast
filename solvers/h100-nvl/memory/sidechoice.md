# Choose the side pair after selecting the main clusters

## Reason for this comparison

I started from all twelve files in 69e0378f. That worker
gave 1271.379 TOPS with the return from the second
warpgroup. It uses a warm activation read comparison to
choose four of the seven 16-block clusters. It leaves
the side pairs in a fixed order. The first pair launches
twelve side blocks in one grid, and the second exchange
has two separate grids of ten and two blocks.

The more recent held initialization trial 66d5e713
reached 1272.455 TOPS, up 1.076 from this parent.
Keeping its parent unchanged here isolates dispatch
and selection from the register initialization change.

I examined the work on assigning the smaller groups
in the promoted 3d0960da by 0xChqrles and the later
11ae5021 by akki-rock05. The two sets of 66 blocks in
each exchange use different weights. Four complete
16-block clusters have room for one more pair. The
other three clusters work with the eight-block grid
and the other five pairs. If that last pair issues
near the blocks that share its weights, there may be
less contention for cache capacity. The current rank
of a pair by itself is weak evidence of placement.
I use CUDA elapsed events around the worker's own
warm activation reads to find a candidate.

## Restoring a single twelve-block side launch

I removed the separate final two-block entry, stream
and completion event. The final product now has the
same three grid sizes as the first pair. It still
waits for the main and middle launches before the side
launch and joins all work before the next stage.
Every block has 384 threads. The launcher retains
the original timeout and ordered recovery paths.

There are six aligned pairs. Four compute fixed
columns 14 and 15 for one of the four row positions.
The two others sweep the final 252 activation rows in
each product. Only one sweeping pair joins the four
large clusters. For this pair the column bit is the
low bit of the local block number. I isolated that
expression before the call to the inlined product.
It is warp uniform. Both members of a cluster have
the same job type. The other five pairs retain the
job selected from a twelve-entry constant array.

The previous work in secondexchangeresult.md had
spills in this combined grid. On the newer schedule
I compared 32 dispatch variants on both exchanges and
18 extra opening variants. One direct column-bit
version had an eight byte frame and eight bytes of
spills in the opening kernel. Using the value from
lane zero in the sweeping pair gave a clean build
with 168 registers in each of the two side entries
in both toolkits. Thirty-five of the forty remaining
kernel bodies match 69e0378f. The changed code is in
the two side products and the three warm read probes.
There are still 336 static matrix instructions across
the paired entries. The overall static count for
these entries went from 15560 to 15688 in 13.4.92
and from 15848 to 15984 in 12.8.93.

## Deciding which pair to move

I kept the original 35 candidate orders of the square
clusters. After that comparison I keep the main order
fixed. Each trial of the extra comparison assigns
two of the twelve side blocks to read the first
activation band while the remaining ten read the
second band. The high byte of the side launch's
order argument is one plus the index of the selected
pair. Its original value of zero keeps all twelve
blocks on the second band in the earlier comparison.
There is one warm sweep followed by seven timed sweeps
of all six possibilities. They alternate direction
and rotate their starting points. The existing events
and scratch storage are reused.

The final pair remains the default. To change it the
fastest median must improve on the default by over
0.6 percent and the other pair must win at least five
of the seven comparisons against the default. Invalid
elapsed values keep the default. Swapping the two
whole jobs permits every candidate while preserving
the block's position inside its cluster. The same
order is used on both exchanges. No decisions use
hardware identifiers. All comparisons use the initial
warm page and finish before capture and READY.

The probe exercises activation reads. The product
also has weight reuse and inter-layer coordination.
The best measured choice for one may be a poor choice
for the other. The full run includes the combined
side launch as well as selection and cannot isolate a
placement effect. The score will not tell us whether
the default order was retained.

## Checks

I replayed 4096 synthetic elapsed tables including
ties, negative and nonfinite entries. All 210 main
and side combinations had 66 blocks per group. I
checked 2661120 read cuts and 10644480 scratch
positions counting all layouts, and verified the job
codes and lane identities. Seven negative controls
failed as intended. A separate complete mapping
test covered 3244032 hidden tiles, 51904512 K
requests, 394800 cluster peers and 6439632 retained
panel pairs with fourteen negative controls.

With the jobs relabeled the two event graphs still
drain. A scheduling simulation covered 1080 traces
including 1048 recoveries. Each host build passed
26 cases, including all six outcomes of the new
choice, invalid times, a setup failure, forced graph
fallbacks and recovery with a later batch outstanding.
The independent arithmetic replay matched 53552873472
sampled hidden scalar products, 13074432 quantized
bytes and 104595456 projection products. It caught
all fifteen injected errors. Separate projection checks
covered all 51904512 partial addresses. No device
timing is available on this development host.
The CUDA 12 build also reports C7519 information for
six unchanged fallback projection kernels. Neither
build gives this diagnostic in the paired kernels.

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
Staging reproduced all 40 kernel bodies with 12.8.93.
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
