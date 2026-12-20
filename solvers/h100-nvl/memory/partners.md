# A single partner notification in each two-block side cluster

## Aim

Can the twelve side blocks finish sooner with a simpler
copy and release path? In the earlier development timing
in tailgroups.md, the slowest four blocks of an ordinary
product finished about 131 cycles per tile later than the
mean of the main grid. That was a different worker on a
310 W NVL. The target here is 0.1 to 0.4 percent overall
if similar behavior persists. A faster side grid will
only help materially if it was delaying the other work
or spending appreciable power.

The control is f135229d. Its 112 main, eight middle and
all partial-grid kernel bodies are unchanged. The earlier
4fd7dbff experiment cut main-grid requests and measured
1252.877 TOPS, so it was set aside. The separate tests
in issuedelay.md screened 144 pairs of issue orders on
the main grid. I used the option of sending just after
the current ready wait for this side-grid experiment.

## Side-grid layout

A complete invocation of the side grid performs 128
visits per block and 16 steps per visit. Each visit
is a dense product for 192 rows and 256 columns with
4096 terms. Denote the side block by b from zero to
eleven. A pair has the same row and complementary
activation halves. The first eight blocks cover
columns 14 and 15 on rows 8i + 4 through 8i + 7
of tiles at visit i. The last four cover rows 1024
through 1055, once for each of four column groups.
They walk forward in every group. The previous loop
reversed on alternate groups to retain up to two
X stages. In this experiment both halves of X are
fresh each step. There is a direct dependency from
each producer to its partner on every step, including
the turns. All 32 supplemental rows are disjoint
from the first 1024.

Let g be the step from 0 to 2047, i be g divided by
16, b mod 2 the half. The first eight blocks have
one 2048-step interval. The last four have four
512-step intervals. On step zero of each interval
fetch the bias into the bank corresponding to the
interval parity. On the first visit of an interval
fetch weights for all sixteen steps. On other
visits retain both weight panels of each of the
last two steps. The new first pair of steps uses
them in the same slot order because the step index
is XOR 14 on odd visits. Fresh W uses one aligned
64 KiB request. The X multicast sends 24 KiB to
both members. The ready count is in bytes including
the optional 1024-byte bias and local weights.

The activation band contains four rows of tiles
and 32 panels. Precompute the initial row address
and include the half index from the start. In
units of 24 KiB add four times the first panel
index and a visit term. In the first eight blocks
the latter is 256i. In the last four it is the low
two bits of i plus 128 times bits two through four.
Both expressions use the same outer multiply. The
full-turn byte counts per grid are 603979776 for X,
1412431872 for W and 24576 for bias. There are
24576 X and 21552 W requests. This adds 24 X requests
in an ordinary side grid or 12 in projection, 576
and 288 KiB respectively, with the same number
of W and bias transfers.

## Ordering

After both halves are ready the front warp issues
the next request, except at the last step. Before
overwriting a slot it has passed the local gate
for that slot and waits for one partner on the
empty barrier. The front warp participates in
the gate with the first warp of each of the other
two groups, 96 threads overall. Only its elected
lane notifies the other block. The sender therefore
cannot issue a second time before consuming the
partner's previous notification. Conversely, for
a partner to return a slot the new activation must
have arrived, so the sender must have completed
its preceding wait. The parity of that wait is
one XOR the low bit of g shifted right by one.
Both partners send on every step. The notification
on the final odd step is omitted for projection
as in the parent. There is no following wait in
that case. The asynchronous projection reductions
continue to use their existing deferred releases.

Bias loads during transitions use a different
bank from the one read by the preceding epilogue.
There are 32 visits between switches. The earlier
visit that used this bank finished long before
the overwrite, since all its readers must make
the intervening local gates. The final physical
X half holding W5 is written only after that
part of the operand has been consumed. Both
projection readers with a deferred release and
the local reader in group zero are modeled.

## Checks

I compared 108 pairs of kernels compiled on CUDA 13.4.92,
then compiled six leading choices with 12.8.93. All 108
passed an independent host replay using the source
address expressions. Two failed the screen for spills
and serialization. The selected side path gives 480 and
547 instructions in the repeated four steps of ordinary
and projection, compared with 574 and 590. Both include
producer branches. They use 158 and 154 registers and
keep the same tensor instruction count and wait count.
The 12.8.93 versions have 496 and 568 slots and the
existing C7519 notices. All other 32 kernel bodies
match the control on each toolchain.

The full layout check covered 8960 layouts, 76231680
tile positions and 64438272 requests including short
grids. I tested all issuing lanes, both rank orders,
the 96-thread gate, notification targets, parity,
multicast addresses, bias banks and retained weights.
The dependency graphs include all 2048 stages in each
of six pairs, the final W5 overwrite and the delayed
release of the projection buffers. They cover 49104
reuse checks per product. Faults in the form of cycles,
absent returns and missing activation dependencies were
caught. Methods, test counts, local commands and earlier
results are in sidetransfers.md and the linked studies.

## Credits and unchanged work

This builds on the 1261.065 alternating-weight worker
f135229d on this account. Keep its full four-row grids
unchanged. The change to one peer in the side grid
draws on the separation of local gates from remote
arrivals in 14967c23 and the explicit last-use tests
in ca4edc28. The tests in 0be6f714, ce76fd98 and
4fd7dbff motivated changing focus to the smaller grid.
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
