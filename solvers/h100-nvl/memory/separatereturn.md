# Return an input from the second warpgroup

## Starting point and public observation

I returned to the contiguous row layout with one extra
ordinary visit in 79f96615. That submission on this
account achieved 1269.976 TOPS. The separate volatile
load experiment in fd36bad4 finished at 1261.121 TOPS.
I removed those changes. The schedule here keeps all
twelve files of 79f96615 with a change to layer_flow.cuh.

In the 1276.698 TOPS submission 11ae5021 by akki-rock05,
thread 128 returns the input as soon as the last transfer
is ready. I examined the code at
4bbf1f49921772d0bfc777bd01310c9174b61226 in the public
run 50644944351. My earlier reader change in 3302f964
used the first warp for both the release and the next
request, and changed the input pointer lifetime. That
run gave 1266.678 TOPS. This experiment separates the
two roles in the newer contiguous layout and keeps
the acquire at step 14. It does not use a phase delay.

## Timing of the handoff

The last input request for a visit goes out during
step 14. The reader obtains the next publication after
committing the matrix instructions of that step. This
is a bounded wait, with the original timeout and
disjoint drainage paths. Success includes the acquire
and the proxy fence for the next activation. I kept
this check after issuing the final transfer of the
current visit. A timeout then cannot change the source
used to issue that transfer.

At step 15, every warp waits for the completion of
the current stage before starting the next request.
There are two distinct threads of interest. Thread
128 can now add one to the consumed counter on the
last visit of each row. This precedes the stagger
barrier between groups one and two. The elected lane
of the first warp handles the first transfer for the
next visit whenever one exists. It also checks the
old slot is empty before writing the new panel.

A reader returns a global activation once all its input
copies have arrived. Its multiply reads the independent
shared copy. Protection against overwriting that shared
copy is unchanged, with the separate group retirement
and cluster return protocol. In the two sweeping blocks
there are eight visits per physical row. They return
one credit only at the end of the eighth visit.
The fixed blocks return once per visit. Reader and
writer both use a GPU scope release reduction for
the counter increment. The preceding value is unused.
There is no new dependence on the order in which the
two warpgroups advance. The writer still publishes at
step 1 of the following visit with the existing split
barrier, plus the final flush.

## Dependency and fault tests

I added an event after each group's stage arrival to
model the earlier release separately from multiplication.
The first negative test unexpectedly drained. In the old
model a deliberate move of writer publication to step
14 created a cycle. With the new schedule, at step 14
the final transfer can already be in flight when the
first warp begins its wait. Group one can therefore
make the return that unblocks the writer. Moving that
same reader wait up to step 13 restores the cycle in
the control. I ran both settings on short graphs and
retained the original step 1 publication in the code.
Other controls detect a missing publication, a duplicate
return, a misplaced full barrier and a dependency from
final arrival back to its own release.

Both full event graphs drained. Each has 103876608
vertices. They have 177683420 and 178497948 edges and
each counted 131640 publications and returns. This
checks the specified dependencies under a scheduling
model. It does not establish progress on the device.
A separate simulation let the input return run before
or after the next acquisition, or vary per visit. It
observed 15302489 early and 13131751 late returns in
1080 traces including 1048 recoveries. It caught all
six fault injections. I also ran the original 360
traces, layout checks across 35 cluster orders and
a check of the weight refresh on every retained step.

## Compilation and arithmetic

I compiled 24 reader and return combinations on the
earlier 2048-visit layout and 16 more with the new row
assignment. The probes varied the signaling group,
release form, acquire point, polling form and timing
of the next request. I kept the original acquire loads
and bounded retry. The full CUDA 13.4.92 build contains
15560 static instructions in the seven paired entries
against 15552 in the parent. The main opening entry
went from 3144 to 3136. The intended difference is
in waiting on the last transfer. Static counts alone
do not say whether the separate issue helps.
Both compiler versions reproduced the 34 unaffected
kernel bodies, without a stack frame or spills in
any of the 41 kernels.

The reference replay sampled 17024 tiles including the
boundary of each 3 GiB window and the final short sweep.
It matched 53552873472 scalar hidden products, 13074432
quantized bytes, 104595456 projection products and
25536 outputs. Fifteen injected faults failed the
comparison as intended. Separate checks cover all
51904512 reduction addresses and the output order.
The host dispatch suite exercised nineteen successful
and recovery paths per compiler.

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
