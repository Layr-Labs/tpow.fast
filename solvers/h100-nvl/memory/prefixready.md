# Acquire the first eight columns of the row separately

## Starting point

This trial starts from the twelve source files of
69e0378f. That worker reached 1271.379 TOPS with the
input release by the second warpgroup, drawing on
11ae5021 by akki-rock05. The paired grid spends part
of each row waiting for publication from sixteen
writers, even though its first two requests need
only two of those sixteen contributions. If the slowest writer is in the second
half of the request order, the reader might be able
to overlap the wait with useful work. This would
cost one extra acquire and proxy fence per reader
visit, along with arithmetic on the writer.

The separate change to the side dispatch in
83218ca1 scored 1271.555 TOPS. I retained the
older four-grid closing exchange and will compare
the two acquisitions with its direct parent.

I revisited the earlier separate counters in
columnpublication.md. That experiment at 308 W
found an estimated 0.207 percent gain with a
0.198 percent standard error for eight groups
over the single counter. It was inconclusive.
This version keeps a single counter per row
and adds only one acquisition. The ring shape,
processor assignments and operating point also
differ from those tests.

I modified flow.cuh and layer_flow.cuh. The full,
stationary portion of each product still occupies
64 blocks. A separate pair covers 252 more rows.
The roles in the two products are reversed as in
the parent. The main and middle clusters, the split
side dispatch, the activation ring, the projection,
the 128-byte weight refreshes and the placement
selection are unchanged.

## One release for each writer

Each of the sixteen blocks writes one 256-column
portion of the 192-row activation. Each portion
uses two 128-column panels. On even visits the
first eight requests read portions zero through
seven. On odd visits the paired K traversal uses
t XOR 14. It reads portions fourteen and fifteen,
then twelve and thirteen, down through eight and
nine. This permutation is its own inverse. The
writer knows at compile time how many requests
to cover and determines the right group from its
own column number and the parity of the row visit.

The first group adds 33 per writer to the row
counter. The second group adds one. These are
the existing release reductions, after all 384
threads have arrived at the publication barrier.
The counter starts at zero and is specific to one
row in one exchange. There is no wraparound and
the maximum is 272. A value of at least 256
requires all eight writers from the first group.
If one is missing the largest possible value is
seven times 32 plus fifteen, or 239. When all
eight are present the smallest possible value
is 264. Only the complete row can reach 272.

The two writers that sweep the final rows still
add one each at the end of their eight visits.
Both are required at the first wait. The same
rules apply to the final flush of either group.

## Ordering and recovery

The first wait precedes the very first request
or takes place after the matrix issue at step 14
of the previous visit, counting from zero. The
second wait takes place after step 6 has issued
request 7 and committed its matrix work. It must
finish before request 8 can issue. The elected
thread does the global acquire and the async
proxy fence at each of these boundaries. Each
multicast can therefore start after its sources
have been published. The acquire for a later row
does not replace the second acquire for this one.

There is still a single return for the whole
input. Thread 128 makes it after observing the
last transfer at step 15. Writers must still
obtain all sixteen returns for a reused slot.
The partial read gives no additional permission
to overwrite the slot.

Both waits use the existing bounded loop. A failed
late wait can leave the first half in flight.
Those transfers refer to the real row and remain
protected by its normal return. The elected lane
redirects new input requests to the reader drain
range. Writers that fail the return wait redirect
their stores and suppress publication. Each group
finishes its own transfers and barriers. The host
reruns the failed work after the grids have joined.
A late timeout can waste work, but the incomplete
row is never taken as a completed result.

## Counter and schedule checks

I compared twenty builds varying the group size,
the distance of the second wait from the first
late request and the point within the step. The
chosen build waits as late as possible in that
step, with the half-row boundary aligned on a
multiple of four. Other choices did not always
compile cleanly. The mixed side path had an
eight byte frame in the six-column and ten-column
versions with the second wait before issuing request 5
and request 9 respectively, numbering from zero.

I enumerated 1574880 publication subsets across
the two exchanges. This included every subset
of sixteen columns on each ordinary row position,
both parities and the final visit. Exactly 6120
of these cases could start without the full count.
The sweep tests used both writers and included
all 252 rows per exchange. The test matched
4325376 actual transfer steps against the selected
column groups and caught eight injected faults.

The dependency graphs each have 103885056 nodes.
Both drained with 131640 publications, 131640
input returns and 131136 second acquires. The
two graphs had 178011260 and 178825788 edges.
Faults included erasing a required early post
and creating a cycle across the input return.
Independent queue tests ran 1080 schedules,
including 1045 with forced recovery. There were
3818490 first reads with only part of the row
published, and 1372 successful first reads with
a timeout at the second wait. The model checked
every live column generation, returned slot and
drain range. It rejected eight mutations. The
simulated frequencies do not estimate how often
the early acquire will help on a device.

With CUDA 13.4.92, the seven paired kernels have
15848 static instructions in total, up from 15560
in the parent. There are 320 static instructions
for 64 by 256 matrix multiplication in both. All
34 other kernel bodies match on both toolkits.
The independent checks matched 53552873472 scalar
products for sampled hidden layers, 13074432
quantized bytes and 104595456 projection products.
They caught fifteen injected errors. The test
of the addresses of the partial results covered
830472192 writes. The host mock passed nineteen
dispatch and recovery scenarios per build.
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
