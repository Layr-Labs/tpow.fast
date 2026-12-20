# Alternating weight pairs, 2026-12-20 UTC

## Reason to test

The [previous split](columnsharesresult.md) scored
1253.398 TOPS against [1257.295](compactbandsresult.md)
for the compact four-row schedule. Try the other
direction. Keep the 12 KiB activation payloads of
that control. Have two ranks per column supply all
weights in a step. The b3b59f7d trial by 0xChqrles
suggested trying a different number of releases for
these senders. Change the pair on every step so
that the assignment to each slot stays constant.
Target 0.3 to 0.7% relative to the parent. Include
a second change to the [warm selector](warmweights.md).
Use the live 36 MiB activation prefix of the second
hidden product after warmup. This gives representative
positions for both bands. Write the checksums in the
next page. The two effects will not be separable.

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


## Code generation and tests

The six x3479 to x3486 probes tested the activation
selector with two projection staging choices and three
commit choices. Two generated extra dependency waits.
I retained the parent commit pattern. Of 96 z3487 to
z3582 builds, 84 had no spill or C75 warnings in the
two full CUDA 13 main kernels. These prototypes include
a version without the final return guard and cannot
be promoted. I rejected the entire set after the phase
check. Of 32 guarded variants d3583 to d3614 with the
adjacent pair, 19 passed that compiler screen. d3607
had a shorter projection loop but used 168 registers.
I selected d3591 with 156 there, preserving the 467
instruction ordinary loop in the reduced build.
x3615 removes the unused register staging branch
and repeats the prefetch as in the early worker.

The full CUDA 13.4.92 sm_90a compilation used 164
registers in ordinary 4 by 4 and 160 in projection.
The four-step loops took 465 and 528 instruction
slots in the listing, against 454 and 494 in 3f595331.
CUDA 12.8.93 gave 163 and 164 registers and 483 and
549 slots. This is a risk for the larger change in
communication. Both versions have zero local and
stack storage in 34 kernels. Six C7519 warnings on
CUDA 12.8.93, none on 13.4.92, as in the parent.
Both retain unused-name warnings.

The host program checked all 35 layouts, both cluster
modes and 128 lengths. It verified 76231680 tile
positions and then replayed 64438272 requests with
25 negative controls. Checks include 368640 pairs
of matrix descriptors, 98304 masks and all bytes of
the 16 MiB weight layout. A separate adaptation of
the packing, asynchronous loads and projection
addresses verified 2560 descriptors and 2621440
bytes. First test three label bytes separately,
then 17 independent inputs with shuffled labels.
It caught all four damaged cases.

Using a node for issue and a later one for completion
of matrix instructions, the two full launches gave
5046272 vertices and 8915760 links on the ordinary
product, 5246976 vertices and 9258816 links on the
projection. The graph checked the last ordered phase
before each of 1146320 returns and 1217664 uses of
a slot in each product. Both sorts succeeded, with
two cycles detected in the negative controls. It
also rejected removal of a single remote return.

The selector adaptation checked 1703116800 vector
addresses, 1774080 thread results, 210 timing cases
and all 2566 injected call failures without event
leaks. It rejected thirteen altered programs. Stream
ordering passed across 811008 schedules, including
405508 graph paths and ten fault controls. The dense
CPU test matched eight standard digests, six activation
prefixes, three Rust comparisons and all 512 public
units. The two sandbox host checks passed eight
entries each. A staging rebuild reproduced 34 kernels.
The development host has GCC 13.3 and CUTLASS 3.9.2,
no device or driver. Score, spread, efficiency, clock,
power, temperature and CPU use need an official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
