# Move four more rows to the stationary blocks in each exchange

## One change from the held initialization worker

This version comes from 66d5e713, which reached
1272.455 TOPS. It keeps all twelve source files
and changes two constants in flow.cuh. The main and
middle blocks use the shared starting word in the
ordinary products. The projection paths retain their
32 early assignments and 96 later assignments. This
is a separate comparison from changing the number
of early projection assignments.

The two added visits per fixed block are motivated by
ca882982 by dumbjack. I checked the ten top-level files
at 2281309c60368d0abf65463f7fca73a25ce1e327 against the
public manifest from run 50649094240. That worker reached
1275.468 TOPS with two visits shifted to the ordinary
group in both exchanges. It also used a different
projection transfer and an 80 and 48 assignment split.
The timing does not isolate the visit count.

Our initial larger redistribution in 1411d36d gave
1247.455 TOPS with a different ring and workload.
The smaller transfer of four rows in 79f96615 gave
1269.976 TOPS. It drew on 11ae5021 by akki-rock05
and be2274ea by 0xChqrles and retained our 8192 byte
projection copy and direct reductions from 114c2f42.
The return by thread 128 comes through 69e0378f.
The fixed pair of weight sources per column comes
through 8c9ed119. The single scalar read per thread
comes from the experiments with fd36bad4 and the
register study in heldinitialresult.md.

## Arithmetic of the redistribution

A full exchange has a consumer group of 66 blocks
and a producer group of 66. Within either group
64 blocks keep one column and row position for the
whole launch. Each takes one additional visit over
the parent. The two remaining blocks sweep columns,
finishing all sixteen in eight visits per 192-row
tile. Both now take 32 fewer visits than in the
parent. Their length went from 2016 to 1984. The
ordinary length went from 2049 to 2050. The number
of output tiles per product remains 135168 because
64 times 2050 plus twice 1984 equals 135168. The
change is applied in both exchanges. The fallback
grids keep all their original lengths.

If all blocks start together and perform at the
same rate the extra ordinary visit costs about
0.049 percent. If a sweeping block is slow it
may benefit from the 1.587 percent reduction in
length. Under a fixed per-visit model with one
cost for each class, equal completion times need
a sweep visit to be 2050 divided by 1984 times
the ordinary cost, about 3.33 percent longer.
The old point of balance was about 1.64 percent.
The two pairs can have different costs and the
real barriers couple their schedules.

## Boundaries and storage

The ordinary range uses tile rows zero through
8199. Physical row 8200 is the first sweeping
row. The last 248 rows constitute the sweep.
Both products agree on each physical row and the
bias bank before any copy is issued. Ordinary
addresses still have the three GiB base changes
at rows 4096 and 8192. All rows stay
within the 8448 tile rows of the activation bank.

The last ordinary visit now has odd parity and
uses the reversed pair order. The first two K
requests can still reuse the previous weights.
On the last sweeping visit the two blocks write
columns 14 and 15. The complete row gets two
publications. Each ordinary row still
needs sixteen publications and sixteen returns.
The writer and reader drain ranges, the return
from the second warpgroup, both recovery paths
and the 128-byte refreshes are unchanged.

## Tests

I replayed 540672 hidden tiles, 8650752 requests
and 1073392 retained pairs. The address and role
checker caught twelve injected faults. The two
dependency graphs each drained 103927296 nodes.
One had 177695100 edges and the other 178509572.
Both completed 131696 posts and 131696 returns.
The queue tests covered 1080 schedules including
1047 recoveries. I also checked 2361528 remote
returns and 32784 refreshes for one square
cluster in each of the two product roles.

The arithmetic test included visits 1976 to 1983
on the sweep, no sweep at 1984 and ordinary work
through visit 2049. It covered both sides of the
two address windows, 17216 tiles, 54156853248
scalar hidden products, 13221888 quantized bytes,
105775104 projection products and 25824 outputs.
Fifteen mutations failed as intended. A separate
replay covered 830472192 writes to the partial
results. Both host builds passed all nineteen
dispatch cases. On both toolkits the seven paired
kernels changed and 34 other bodies match 66d5e713.
There are still 640 ordinary accumulator destinations
using the held general registers. The older compiler
reports its six C7519 diagnostics in the unchanged
fallback projection kernels. Both paired builds
are free of spills and serialization diagnostics.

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
