# Form the fixed activation address directly from each band

## Source and opportunity

I started from all twelve files in 66d5e713.
That run reached 1272.455 TOPS, with a median SM
clock of 1408.875 MHz. I kept its initial register
word, the independent release from thread 128
in 69e0378f, the ranges from 79f96615, the fixed
weight addresses from 8c9ed119 and the projection
layout from 114c2f42. The held word uses the earlier
scratch region from fd36bad4. Only layer_flow.cuh
changes here. The timing for 90f07d97 tested a
different physical order and c7025c62 tried moving
another four rows. They reached 1271.825 and
1271.283 respectively. This experiment retains the
original order and 2049 and 2016 visits per block.

A wide input spans 8448 tile rows. In the previous
version the issuer found a row, split it at a
4096-row boundary, converted the low part to a
strip index and a row inside a strip, then added
the high address to its base again. That general
formula also covers the two blocks that sweep
the columns. For the other 64 blocks of each
product the row inside a strip never changes.
The issuer can start there and compute the rest
of the address directly.

## Direct input address

One tile of a panel is 192 times 128 bytes.
Its four rows use 98304 bytes. Thirty-two panels
interleaved this way use 3145728 bytes per band.
The writer reads from source plus 24576 times
its line, then advances by exactly one band per
visit. Convert the visit to size_t before the
multiplication. At visit 2048, the displacement
is already 6 GiB. The reader starts with the same
line within the ring. It alternates between two
bands, using the low bit of its visit index.
The old 4096-row window is a whole number of
bands. These expressions therefore agree on both
sides of a window transition. Both paths add the
same panel displacement and preserve the original
source slice within the panel pair. The source
and multicast mask for weights are untouched.

The sweeping blocks retain the general row
formula, which also handles eight visits to one
row. The retained panel pair at a visit boundary
still uses the existing transfer predicate.
Bias, expected bytes, remote returns, group
waits and all launch parameters are unchanged.

## State in the issuing lane

The elected lane in warp zero is the only lane
that both awaits input and makes the activation
requests. The election executes once outside
the loops. It awaits the initial input before
step zero and checks the next one after issuing
step fifteen. If a handoff times out, the reader
uses a disjoint region starting at row 32 to
drain the cluster safely. The issuing lane can
hold a byte offset for that region. Initialize
it to zero and change it to 24 MiB on a missed
input. A later successful wait cannot reset it.
Because 32 is divisible by four, this address
is the same for every panel as adding 32 to
the tile row. The region was already cleared
and allocated during setup.

I left the shared state on every writer because
all three groups need its output address. I also
kept the original shared state for the 1 by 2
opening reader. Six drafts of a broader change
spilled in that kernel on CUDA 13.4. The closing
sweeping reader can hold its own offset. There
is no change to proxy fences, retry limits,
the independent row signal, or host replay.

## Compiled code

I built the full solver with CUDA 12.8 and 13.4.
Both have 41 device bodies. Comparing decoded
instructions to 66d5e713 leaves 36 identical in
each build. The seven paired kernels lose 24 load
sites and 12 stores of the shared word at 0x38828.
The two 4 by 4 kernels retain three load sites
each for writers. There are no spills. I checked
1280 register parities and 640 held accumulator
destinations. The paired bodies still have 320
static large matrix instructions in each build.

For CUDA 13.4, the opening 4 by 4 body shrinks
from 3200 to 3048 instructions and the closing
body from 3216 to 3120. Their two spans containing
32 large matrix operations shrink from 748 and
769 to 682 and 700 for the first pair and from
726 and 764 to 683 and 728 for the second pair.
These static spans include branches. Only an
official run can tell us how much of that work
was exposed on the critical path.

## Independent tests

I compared the extracted source against the full
band and row formula at 8650752 positions. These
include 8626056 positions with an actual input
request. The test also covered 4325376 reader
positions with recovery enabled. Of the writer
positions 1529120 were at or beyond 4 GiB,
including 131072 at or beyond 6 GiB. Eight faults
in the address calculations failed the test.

A separate check covered the election and call
guards. For all 132 reader roles I tried a clean
launch, every first missed row, subsequent apparent
successes and a second failure. The 263412 scenarios
checked 16846896 actual addresses at handoffs,
12635922 in the recovery region. All seven negative
controls failed. Both dependency graphs drained
103876608 nodes. Queue tests covered 32 normal and
1048 recovery schedules. The route replay checked
540672 tiles and 1073272 retained panel pairs.

An independent arithmetic replay included 17024
tiles, 53552873472 scalar hidden products, 13074432
quantized bytes, 104595456 projection products and
25536 outputs. It caught fifteen mutations. The
partial result tests checked 830472192 writes.
Both host objects passed 19 scheduling cases each.
The CPU replay matched 512 reference digests.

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
