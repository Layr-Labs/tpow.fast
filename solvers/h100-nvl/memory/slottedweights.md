# Alternating the two weight senders in a four-row cluster

## Question

The full four-row run 3f595331 scored 1257.295 TOPS.
Reducing the number of transfers as far as possible
in ca4edc28 and making the per-block byte counts nearly
equal in 0be6f714 both lost to that parent. Meanwhile
0xChqrles reported 1264.724 in b3b59f7d, with each
column served by two weight producers. Revisit that
choice with a different arrangement of the return
edges and have the producers exchange roles every
step. Keep all four activation publishers per row.
Also change how we choose the clusters that read the
same rows. The hypothesis is that balancing the two
transfers per block over time can reduce pressure on
the slowest member of a group. The result will test
the whole package. It does not isolate an individual
change.

## Sender assignment

Only the ordinary and projection products on full
four by four clusters rotate senders. The middle,
side, short and portable schedules keep their transfer
plans. Each full main cluster has four rows of 192
activations and four 256-column weight slices. Index
rows by rank modulo four. The four ranks of a row
always provide disjoint quarters of the same 48 KiB
activation strip in each K256 step.

Rows zero and one provide the two 32 KiB weight halves
on slot zero. Rows two and three do so on slot one.
Within each pair the low row supplies the first half.
The reduction panel order reverses in pairs on odd
visits. This leaves both weight halves of the last
two slots in place for the first two requests of the
following visit. Each block then supplies 16 activation
quarters and seven weight halves, exactly 416 KiB of
payload. The initial visit has one additional weight
transfer per block and a private 1024-byte bias. The
entire main launch has 329840 activation and weight
multicasts, down from 430304 in the parent. There is
no reduction in the bytes consumed by each reader or
in the number of integer matrix instructions.

## Protecting the next use

The front warp in group zero collects all three groups
on a named barrier before returning a slot. The block
itself is covered by this local gate. The active pair
receives six remote acknowledgments each, three from
the row and three from the column. Each other rank
gets four, three from the row and one from the other
member of its own pair. Slot counts remain constant
at every reuse, including retained steps.

Why keep the acknowledgment between partners on an
inactive slot? Let r send an acknowledgment to p on
step t. It must come after p has advanced the counter
for this use. A fresh transfer from p orders them
directly. If p is the weight producer for a retained
slot, the other pair receives no new weight bytes.
That other pair was active on t minus one. Its request
for t plus one waits for the return from p for t minus
one. Group zero at p has armed t before making that
return. The same argument applies to two partners,
since they exchange returns on both slots. Group zero
at r issues t plus one before returning t. At the end
of the grid there is no such next request. Skip the
entire last return, drain the local operations and
join the cluster. In projection, the last return was
already omitted by the deferred reduction schedule.

The new schedule has 1146320 remote arrivals in each
full main grid. The CPU graph explicitly caught eight
unproved final returns per cluster in my first draft.
Removing the inactive partner edges from the corrected
schedule broke 2032 order checks in one ordinary cluster.
Removing the cross-pair edges at the two critical slots
broke 6096 in a projection cluster.

## Activations and projection

During initialization, reuse the existing 792-unit
warm product. Compare all 35 choices of four clusters
on the first band using the first 576 units of the
second hidden product in the first page. The remaining
three main groups share the second band with the smaller
grids. All 132 blocks read equal amounts. Use 12 KiB
slices with the same offsets and panel rotations as
the main grid. The last twenty blocks cover a fourth
copy of the second band and repeat four slices per
step to keep their work equal. Write a checksum per
thread in the dead second page. Use CUDA events covering
all three grids, one initial sweep and five timed ones
with rotating and reversing order. Use the fastest
median only if it beats 0124563 by over two percent
and wins a majority of their paired comparisons.
No hardware identifiers are needed. This is a fixed
initialization search, independent of user inputs.
All selected layouts cover exactly the same work.

The projection uses the earlier L1 prefetch and four
asynchronous 16-byte copies per lane of group two.
This frees the registers that held W5 across turns.
Keep the same retired 8 KiB region of X and the same
two group barriers, proxy fence and local notification.

## Validation

The schedule replay enumerated all 35 assignments,
both cluster modes and all 128 positive lengths.
It covered 76231680 positions and a separate 64438272
transfer requests. The latter checks that each required
range is filled once, at 256-byte resolution in the
full main grids. The event graph checked both read
and write phases, including 1217664 reuse checks per
product. The selector test compared 1703116800 vector
loads with an independent address calculation. I also
checked 2560 projection descriptors, 2621440 staged
projection bytes, the column permutation, and the
host event order over 811008 settings. The graph and
compiler screens are development tests. They cannot
measure GPU progress or establish the sign of a
performance change.

## Credits and unchanged work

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
panels.md and placement.md. The new selector adapts the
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
