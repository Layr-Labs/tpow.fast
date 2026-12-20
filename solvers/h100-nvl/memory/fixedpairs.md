# Fixed pairs with an ordered weight refresh

## Motivation

My rotating four-row schedule f135229d reached 1261.065 TOPS.
The two weight suppliers per column in b3b59f7d by 0xChqrles
had motivated that experiment. The latter scored 1264.724.
I am testing fixed suppliers with explicit delivery at every
step to simplify their synchronization and reduce the number
of remote signals. I am starting from the actual f135229d
source. A follow-up cooperative first product in 70d0887d
regressed by 49.401 TOPS and is left out.

## Who sends each slice

Take one of the seven full main clusters, with a block at
each of the sixteen row and column intersections. The row
is the low two bits of the local rank. A row computes 192
output vectors. A column computes 256 channels. Every rank
sends the same 12 KiB quarter of a row of activations as
in the parent. The two lower rows by index provide the two
weight halves for even columns. Rows two and three serve
the odd columns. Each row has two blocks that carry both
operands. Both shared memory slots now have the same peers.
Every block still performs the full 128 visits with 16 steps
of K256 each, including all tensor operations.

The senders now start the weight multicast before the
activation multicast. This order also applies in the full
middle grid, where the original sizes and counts are kept.
The side blocks, short grids, input generation, ordering,
choice of layout, host work and projection method retain
their previous algorithms. The disassembly comparison in
linehandoff.md identifies other changes in compiler output.

## What happens at a boundary

Let g count all the K256 steps in a block and let j be the
step within its visit. The reduction coordinate of j is
j XOR 14 on odd visits and j on even visits. A transition
therefore reuses the weights from steps 14 and 15 for the
next steps zero and one in the same two slots. In the first
visit both requests must load their complete weights.

On every subsequent visit have both weight producers refresh
exactly the first 128 bytes of their own 32 KiB half at each
of these two steps. The source and destination for these
bytes match the preceding use. The rest of the weight half
remains resident. A receiver counts 49152 activation bytes
plus either 65536 or 256 weight bytes on the ready barrier.
The private 1024-byte bias is added once at g equal to zero.

Why include this small request? The counter at a producer
can advance only when it has received all the acknowledgments
for a use. It must also have acquired the preceding phase
before anyone can return a credit for the new use. The
producer acquires that slot, arms its own request and then
issues the multicast. At each receiver the new payload is
part of the count required for the barrier to become ready.
This gives a direct ordering on every remote edge even when
the other bytes of the matrix are resident. In an earlier
model of this design, skipping both transfers entirely
left 4064 cases in one cluster where the model could not
establish the order. The direct handoff fixes those cases.

## Fewer return messages

The front warp of each of the three groups participates
in the local gate. The first group handles release after
the gate. A block supplying activations needs three remote
returns from its row. A block supplying weights as well
needs three more, from its column. The mate returns of the
alternating scheme are gone. The ordinary path can retire
its last slot like any other. Projection keeps the drain
of the deferred readers at the end of the grid.

There are 1032192 ordinary or 1031688 projection remote
returns for the 112 main blocks, down from 1146320. The
new schedule issues 344064 multicasts, up from 329840
and reads 1820672 additional weight bytes. There is a
real risk from uneven work. A block supplying both operands
sends 655616 bytes per steady visit, about 3.3 times the
payload of an activation-only block. This test asks how
those costs compare with a simpler return path.

## Development checks

I compared 96 small pairs of kernels compiled on CUDA
13.4.92, including variants where the activation transfer
was split unevenly. Equal activation quarters with the
weight multicast first tied for the smallest repeated body
weighted by three ordinary products and one projection.
The full main loops here count 456 and 523 instructions
in their four-step sections. The two full builds on 12.8.93
and 13.4.92 match 26 of 34 parent kernel bodies byte for
byte in each toolkit. I checked the two modified products
separately, including the 128 opposite-parity source pairs
in the quantization multiply-adds.

The replay covers 35 layouts, every positive length to 128
and both cluster modes. I tested 76231680 positions and
64438272 requests with independent retained data labels
and 26 negative controls. The dependency graph checked
1260336 reuse relations for each product type. The event
test covers 811008 host schedules. It is separate from the
layout selector test that exercised 1703116800 vector loads.
I checked the 2560 projection descriptors and 2621440 bytes
of projection weights as well. See linehandoff.md for
the failure cases and the assumptions of the model.

## Credits and unchanged work

The initial two-row implementation here was 6afb50d7.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The preceding split experiments were ca4edc28 and
0be6f714. Here every rank has a 12 KiB X transfer.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The inherited selector adapts the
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
7ae45766, f0d8d519 and 486c882d informed the L1 prefetch and projection weight
staging.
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
