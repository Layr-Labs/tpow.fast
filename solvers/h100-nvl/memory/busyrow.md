# Reduce repeated reads of a busy row by the writer

## Which producers wait

I compared the top-level source files from these two
runs to their manifests and looked at the reuse waits
in both exchanges.

* akki-rock05, 04e7c838, 1277.696 TOPS, run
  50654091767 at 4e53e475435a51e0d7bcd96463d1d626d7f22433
* 0x471 using Antigravity, 712f5c3b, 1274.879 TOPS, run
  50657328100 at 836993e2e6c334d5c7f8bea18e282add96b741bb

Both use a 448 ns request on a reuse check that has
already failed. The first entry uses it for the
opening pair's sweeping writer and the fixed writers
in the last pair. The second also includes the two
sweeping blocks of the last producer. There are many
other differences including the projection setup and
the host policy. The two measurements support a test,
but cannot estimate the size of an effect.

This worker comes directly from 66d5e713 at 1272.455.
I retained the one additional ordinary visit, the
independent signal by thread 128 and the original
eight fixed row positions. The adjacent row layout in
our 90f07d97 reached 1271.825. Here the two slots for
the same position are still four tile rows apart.
The two weight sources per column come through
8c9ed119. The single held word follows the startup
study in fd36bad4 and the register reuse comparisons
in b3b59f7d. All changes are in layer_flow.cuh.

In the first pair only the sweeping producer uses
the new wait. Its two blocks each reuse a slot 250
times after the two initial rows. In the closing
pair the projection can leave the other product
waiting to write. Enable this loop for all 66 of
its producers. There are 48 of them in the square
clusters, eight in the middle and ten in the side
grid. Sixty-four keep a fixed column. They need
2047 returns each, with two initial visits free
of reuse checks. The two sweepers add another
500 checks. The change covers 132008 reuse checks
per full bundle. Most may succeed immediately.

## Memory ordering and exit conditions

A producer still tests its old slot at step thirteen
before output. It can reuse it only on an exact count
of 16 or 2, depending on the job. A relaxed device
load checks the count. If complete, the wait goes
straight to a device acquire fence. The successful
load and this fence form an acquire pattern for the
device-scope release additions by the consumers.
The older CUDA 12 build uses an acquire-release
fence. The reader still uses the original acquire
load and the global proxy fence before the TMA read.

A missed load requests a short backoff before the
next poll. This limits traffic to the counter while
its readers are finishing their last transfers.
The shared retry word is checked after every 16
misses. After 8192 consecutive misses, if no peer
has already requested a replay, the producer uses
a release exchange to set that word. Only a
successful count comparison returns true. Failure
still selects the disjoint writer region, suppresses
publication, drains the remaining work and triggers
the ordinary rolling-page replay. The real length
of an instruction pause depends on hardware. The
iteration count provides the bound.

A narrower draft changed only the middle and side
producers plus the opening sweep. That draft affected
three kernels. I checked the number of sites in
both binaries to make sure the fourth kernel here
also changes the 48 producers of the square grid.

## Offline checks

I extracted the PTX operations of the new wait and
translated the branches, comparisons and flag updates
to a CPU loop. Its independent reference compares the
index of the first matching count with the next
abort check and the exhaustion limit. For targets
two and sixteen it checked 185356 arrival and
cancellation combinations, including the first
and final legal polls, late arrivals, every position
of the abort flag and ties at the end of a group.
There were 107892 successful reads, 77464 failures
and twelve instances of setting the retry flag.
Seven mutations to the limit, interval, arrival,
abort rule, pause, fence and retry publication failed.
This is a control-flow check only.

I inspected both complete disassemblies. Four
kernels contain the single requested pause each.
In each case the immediate success branch skips
the backoff, retry check and timeout exchange.
The exit includes the cache invalidation for
acquire. The older build also includes a GPU
memory barrier. Thirty-seven other device bodies
match the parent exactly. Both builds preserve
the register parity of 1280 operand checks on 320
large matrix instructions, the 640 held accumulator
assignments and the previous register counts.

The two dependency graphs each drained 103876608
nodes. The queue checks covered 32 normal and
1048 recovery schedules. The address replay
covered 540672 hidden tiles and 8650752 requests.
Separate checks covered the two transfer senders,
the projection weights, the 830472192 writes to
partial outputs and all 19 host dispatch cases
with each compiler. The arithmetic replay checked
17024 tiles, 53552873472 scalar hidden products,
13074432 quantized bytes, 104595456 projection
products and 25536 outputs. All 15 injected
arithmetic and address faults were rejected.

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
