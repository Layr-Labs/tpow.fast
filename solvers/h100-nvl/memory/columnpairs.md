# Sharing a column in four ordinary side pairs, 2026-12-20 UTC

## Starting point

Use f135229d (1261.065 TOPS) as the parent. Changing
768 to 384 activation rows on this parent gave 1259.592
TOPS, as recorded in [the pitch comparison](shortstrideresult.md).
The [side group study](tailgroups.md) on an earlier
310 W H100 NVL reported a 0.448 percent improvement with
a paired standard error of 0.102 for the ordinary product
in sx6. The same allocation lost 0.433 percent with
standard error 0.162 for the projection. These were
development comparisons on a different worker and board
setting. Test the allocation on the ordinary full side
product only, with the current paired weights. The 192-row
pitch lets each of these blocks fetch all 48 KiB of input
using one transaction. The common pitch affects every
layer and remains a potential cost in the other kernels.

## Procedure

The first four pairs each use two adjacent tile rows
and one shared column. Columns 14 and 15 each have
two such pairs. The final two pairs keep their horizontal
layout. Each rank sends one piece of the operand shared
by the two readers. The other operand is fetched with
a one-bit mask. In the first four pairs the mask for W
contains both ranks. For the other pairs both ranks
appear in the X mask. There are no additional blocks,
streams, launches or inter-cluster dependencies.

A 112 KiB stage contains panels X0, X1, W0, W1 at 0,
24, 48, 80 KiB. For the first two steps after a tile with
the same column, reuse W and fetch X at every step.
With a shared W each publisher still sends the first
128 bytes of its retained half, an idea from df9fcf38.
The request therefore precedes the other rank's credit
on every use of a slot. With a private W there is already
a shared X transfer and no W refresh is needed. Both
directions keep their old local and remote returns.
Column changes fill both weight slots and fetch the bias
at step two. A second bias bank avoids reusing the bank
of the preceding column during overlap.

## Quantities and compilation

For one ordinary full product, summing global requests
once per issuer and omitting biases, the original side
grid reads 603,389,952 activation and 1,412,431,872
weight bytes. The new path requests 1,006,632,960 and
942,405,632 respectively. Thus 384.5625 MiB more X,
448.251953125 MiB less W and 63.689453125 MiB less total.
Peer transfers total 671,873,024 bytes across
all 12 blocks. There are 24,576 X requests,
23,584 W requests including 2,032 partial refreshes,
and 24 bias requests. Cache behavior determines the corresponding
memory bus traffic.

I compiled 64 ways to share an issue path for a local
and a multicast transfer in the side product. The
shortest inner loop still had 641 static instructions.
I then built 32 versions with two masks and 32 more
with row and column bases outside the step loop. The
best loop lengths in these last two sets were 572
and 526. The 526 version also fetched an unnecessary
128 bytes per retained private weight. I chose 532
with W first, two masks, relative address increments
and no private refresh. Eight finalists were rebuilt
on CUDA 12.8.93. Scratch invocations included

```bash
python3 v49gen.py
python3 v49more.py
python3 v49blend.py
bash sbo.sh v5085 13
bash sbo.sh v5085 12
python3 v49clean.py
bash v49pair.sh v5105
bash v49dense.sh v5105
bash v49graph.sh v5105
bash v49desc.sh v5105
bash b49map.sh v5105
bash b49store.sh v5105
bash b49sel.sh v5105
python3 b49verify.py v{13,12}/v5105-art/asm
```

The complete CUDA 13.4.92 build contains 34 kernels.
The side ordinary loop has 532 static instructions
and uses 162 registers, against 574 instructions in
f135229d. The main and middle ordinary loops contain
465 and 466 instructions. The three projection loops
have 528, 525 and 581 instructions. The 12.8.93
ordinary side loop has 548 instructions. All kernels
on both toolchains fit without local stack or spill.
The older compiler issued six familiar C7519 messages
for the projection. The new one issued none. Each
of the 12 hidden kernels has 128 quantizing IMAD
instructions with opposite register parity. On each
toolchain 18 of 34 bodies were identical to the
768-row control.

## Verification

The transfer test extracted the actual address and count
expressions, enumerated all 24,576 issues and reconstructed
the contents of both physical slots in both blocks of
every pair at 128-byte granularity. This checks 9,437,184
activation and 12,582,912 weight pieces, including
retained data, plus exact mask destinations, stage parity,
transaction totals and output ownership. Seventeen injected
faults failed the test. A second replay copied the requested
input and weight bytes and computed one complete row in
each of three warpgroups in all 1,536 side tiles. All
4,831,838,208 signed products contributed to sums that
matched an independent scalar layout. All 1,179,648
quantized bytes matched as well. The nine injected
corruptions changed raw sums or outputs.

A dependency graph with 540,696 events and 800,232 edges
checked the paired schedule over all visits. It checked
24,552 peer waits, 24,576 return orderings, 49,104
dependencies on previous users, 4,608 bias reads and 24
bank reuse dependencies. Three cycle injections and three
removed edges were detected. This models ordering without
predicting hardware latency. The descriptor test checked
737,280 pairs and 98,304 masks. The separate common-path
test retained the original horizontal controls for the
unchanged projection and partial routes.

The pitch test checked 51,904,512 activation vectors,
32,768 main panel starts and 6,536,192 input half-panel
starts across 128 lengths. Host replay of the output
conversion checked 95,944,704 stores and all 1,535,115,264
bytes across both grid choices. A separate assembly trace
checked both tools' full ordinary conversions. The route
selector test exercised 35 choices, 210 timing cases,
2,566 injected call errors and 1,703,116,800 vector
accesses. The runner test covered 811,008 schedules,
2,433,024 bundles and 405,508 graph paths.

Hardware timing and correctness on Hopper require the
official run. The local machine is CPU-only. No score,
peak, clock, spread, power, temperature or CPU-usage
measurement is available from these development tests.
