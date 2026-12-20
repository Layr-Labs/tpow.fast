# Share the published row count across columns of a cluster

## Sharing one publication count

In 66d5e713, at 1272.455 TOPS, a writer posts its
contribution to the row after all three groups
finish their previous stores. The 16 writers for
a fixed row share a single word. Each of the 16
readers separately acquires that word. Within a
4 by 4 cluster, four of those readers are in the
same row and use the same value at the same time.
A 4 by 2 cluster has two such readers per row.

I kept the twelve files from that run and edited
only layer_flow.cuh. The experiment keeps the
original counters, polling bound, fixed senders
from 8c9ed119, visit ranges from 79f96615, reader
return by thread 128 from 69e0378f and projection
layout from 114c2f42. The held word uses the region
from fd36bad4. The 1272.659 TOPS of a08f90e7 was
too close to the parent for a reliable inference
about the starting value, so I retained 0x140000.

## Assignment

In each cluster row pick the column given by the
row number modulo the number of columns. This puts
the four leaders on the diagonal of a square.
The elected issuer of a leader block performs the
original acquire poll on the global publication
count. The entire first warp participates in a
vote on its result and a warp synchronization.
Lanes one through three each notify one peer by a
release arrival in that peer's shared memory. Only
lane one participates in the 4 by 2 case. The peer
rank is the local rank XOR four times the sending
lane number. The same row receives each signal
exactly once, with no self signal.

Only the elected issuer of a follower waits for
the phase, using cluster acquire semantics. All
issuers retain the global proxy fence before the
async transfers. I use an eight-byte gate in the
second bias bank and a separate word next to it.
Fixed readers only use the first bias bank.
The single-row blocks still use both bias banks
and their original per-block wait. They never
refer to this gate. No new shared bytes or launch
attributes are required.

I checked the release and wait ordering against
the [PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier).
Initialization is before the cluster rendezvous.
The initial acquisition is before stage zero.
Every following acquisition is at step fourteen
of the preceding visit. There is one notification
per follower per visit. If follower B has not
observed its phase, B cannot issue the activation
slice for step zero. The leader requires that
multicast at step zero. It cannot reach step
fourteen to send a second notification until
after B has observed the first one. This also
prevents an early overwrite of the extra word.

## Timeout behavior

If the leader misses a publication, the issuer
stores the original reader displacement of 32
tile rows. Each participating lane also writes
that displacement in its peer's extra word before
the release arrival. A follower reads that word
after its acquire and sets the local displacement
it uses for its own requests. The extra word starts
at zero. No later success can change it back.
Only the issuer changes its own live address.
The separate incoming word allows the signal to
arrive while an older input is still being read.
The writer and reader fallback regions stay
disjoint. The host can replay the entire bundle.

## Traffic and compilation

A full opening pair has 131640 publication checks,
including startup. Of those, 49680 stay global and
81960 use peer barriers. In the closing pair
33288 stay global and 98352 use peer barriers.
The counts include the side readers and do not
assume how many attempts a global poll takes.
This does not change the number of row returns.

In a first version the same thread sent three
arrivals in sequence. The CUDA 13.4 square reader
showed three separate memory barrier sequences.
I rebuilt using three lanes of one warp. The
disassembly now has one sequence at each call
site. For both CUDA 12.8 and 13.4 I checked the
shared gate initialization, both waits, the
acquires and reads of the separate word, the
vote, the conditional remote store, its memory
barrier, the arrival and the async proxy fence.
The checks cover the three kernels with relays.
Both builds retain 41 device bodies, 36 unchanged.
All paired bodies are free of spills. They keep
the 320 large matrix instructions, 1280 operand
parities and 640 held accumulator destinations.

## Schedule and payload checks

The extended dependency graphs have 104147076
vertices per pair and 177946634 and 178761162
edges. I checked the path from observation of a
signal to the next use of its phase through the
stage zero arrival and the leader's work on steps
zero through fourteen. The two graphs had 81920
and 98304 such paths. Both drained without cycles.

In 1080 separate queue traces, 295 drained normally
and 785 exercised recovery. All 19473696 notices
were observed. There were 7254865 notifications of
failure and 7254951 observations of the persistent
offset, including later successes. Ten deliberately
faulty schedules or checks failed. The route tests
covered 540672 tiles, 8650752 issue positions and
1073272 retained panel pairs. The output replay
checked 830472192 writes. The independent arithmetic
test covered 17024 tiles, 53552873472 scalar hidden
products, 13074432 quantized bytes, 104595456
projection products and 25536 outputs. It caught
all fifteen mutations. Both host objects passed
19 scheduling cases each. The CPU replay matched
512 reference digests.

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
