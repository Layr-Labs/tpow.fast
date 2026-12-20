# Pair a full first bundle after the model join

## Why the first launch is different

Our ce010fd7 worker scored 1272.942 TOPS. It
assigned the writer reuse check to thread 128 of
the fixed clusters. Its ordinary clusters retain
the startup value from 66d5e713, which reached
1272.455 TOPS, and its reader returns the input
through thread 128 as in 69e0378f. The current
worker starts with these twelve source files
and changes three host sites in tpow_solver.cu.

I compared the schedule with the 1277.010 TOPS
run 0946b140 by Antigravity on this account. Its
source at ec52448b3862eda64e6e0170b9e89d9c2ba8c1f9
uses the pipeline even for some partial final
batches. That result reflects several changes
to the ring, the waits and the counter clearing.
The question I want to isolate is how much more
of our own work can use the existing two pairs.
In the parent, even an initial input of exactly
101376 units uses four separate hidden layers.
It is the same size as the following full launches.
The difference is the concurrent preparation of
the seed-dependent weights.

There is one such first batch per call. Moving
it onto the paired path can save the associated
intermediate storage traffic and the cost of
issuing the repeated page kernels from the host.
Only one full batch changes even in a very long
request. The gain might be too small to resolve
or the direct dispatch may have additional costs.
I have kept the first input operation, short tails,
host suffix policy and all graph choices fixed.

## The join that already protects the weights

The model is prepared with fresh input every call.
The model fill on the main stream publishes the
raw data. The side stream waits for that event,
and can then work on the hidden matrices while the
main stream orders the first product. The side
stream waits for the labels from the main stream
before placing the four square matrices. The event
S.packed follows the final repack.

The very first input product still runs directly
on the main stream, with its original limit of 42.
The weights for that short product are ready in
stream order. At the end of the product the main
stream waits on S.packed. The check of eligibility
and any dispatch of the first paired layers come
after that wait. Clearing and the event for their
side grids follow in the same stream. The event
transitively covers the main input product, the
input descriptor copy and the weight preparation.
This orders the three grids of the first exchange.
Their completion precedes all four grids of the
second exchange. These in turn precede the output
kernel, recovery flag copy and slot completion.

The eight full input pages occupy the beginning
of the allocation. The raw workspace used during
model preparation is in the additional page beyond
that interval. Both banks of the paired path have
space for all 8448 tiles of 192 rows. The compact
regions used between successive products are the
same ones as in ce010fd7. The positions in the
last two clusters and the change of roles in the
second exchange are unchanged.

## Pair selection and replay

The single eligibility function now checks for
the large cluster path, paired execution being
enabled and an exact length of 101376 units.
It is called both when dispatching the bundle
and when recording the pending slot. The initial
call still goes directly through emit_bundle_ops
with its first flag set, so that the model wait
and early input dispatch are preserved. Captured
full launches after it use the same eligibility
as before. Every short batch, including the 792
unit preparation case, uses the rolling-page path.

The paired launch initializes its own retry flag.
After its event the host checks the same slot that
owns the input descriptor and output buffer. If
the bounded waits failed, paired execution and
bundle graphs are disabled. The host can issue
the original independent path again from the same
descriptor after any work already queued. It
synchronizes before issuing that output. This
also handles two failures in adjacent slots.
Replay does not require the special first-launch
model join because the original direct dispatch
has already waited for it. No assumption about
the relative start time of concurrent grids is
needed for recovery.

## Checks with the two host builds

I linked the actual compiled host launch code to
a CPU model of the CUDA calls. Each event records
the progress of the issuing stream and everything
it has already joined. Each wait imports those
values into the waiting stream. For each of the
seven new direct launches I checked the actual
dependencies on the final weight repack, the input
descriptor transfer and the input product, in
addition to the reset and completion checks of the
parent. This also covers both explicit joins and
the forks that use launch completion events.

Both CUDA builds ran the same 19 scenarios. The
ordinary case registered 41 device kernels and
launched 60 graphs including model preparation.
It completed 49 paired bundles including five
direct ones, covering 35 direct grid launches.
There were 409 event checks. The seven input
lengths were 1, 400, 4194304, 101377, 405505,
202752 and 101376. Each range ended exactly at
the upper boundary of the valid unit interval.
The completed output count was 5005715 units,
with no holes, duplicates or failed slots emitted.

Other cases force failures of allocation,
configuration, graph construction, graph upload
and individual or adjacent paired launches. I
also injected five errors in the simulator for
each compiler. Three broke the necessary ordering
of the new launches with respect to the repack,
descriptor or input. One suppressed a failed
flag. One changed the start of the input on
retry. The corresponding assertions caught all
five. This tests scheduling on the CPU. Execution
on an actual cluster and elapsed time remain to
be checked on the official H100 NVL.

## Independent comparison to the parent

All 41 native kernel bodies were byte-identical
to ce010fd7 in separate comparisons with CUDA
12.8.93 and 13.4.92. This includes the five
ordinary paths with the held value in the final
16 bytes of shared storage, the 2049 ordinary
visits and 2016 sweeping visits of 79f96615,
the two short refreshes from 8c9ed119 and
the projection from 114c2f42. I checked the
320 static large matrix instructions, the
1280 register parity constraints in the paired
paths and the separate 1536 parity constraints
in the independent hidden products. The host
change leaves the retry protocol, activation
formats, output arithmetic and digest bytes
unchanged.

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
