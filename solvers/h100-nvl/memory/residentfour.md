# Four-way weight multicast with resident activations

## Prediction before changes, 2026-12-18 UTC

The 192 by 512 [pair](residentpair.md)
holds three activation slabs for three compute
warpgroups and only shares weights across
two ranks. A different layout can cut that
weight stream in half for a smaller output
row count. Use 128 by 1024 per block with four
equal 256-column products and two compute
warpgroups. Following the public notes of
0xplemonade on 7d7c5874 and ad67ec55, keep
some intermediate values in registers. Use
the same K128 double-buffered weight stream
and two compute groups for both layers. The
first output goes into a free 32 KiB slab, the
next two remain in 64 registers per thread,
and the fourth reuses one original input once
all remote reads have completed. Store the
two delayed slabs before the second product.
Each CTA uses five 32 KiB activation slabs
and two 32 KiB weight slabs. The space left
fits a single 1 KiB bias and all mbarriers.
Multicast weights across four adjacent ranks,
sharing each 8 KiB transfer. The 112-block
grid takes 48 turns. As before, 20 side
blocks finish the remaining 160 tiles of
192 rows and continue to use global scratch.

Compare with the two regular grids over the
same rows using complete byte comparisons.
Target a 2% improvement on the pair through
less traffic. If register pressure forces
spills, shorten or split the lifetimes.
The first test will exclude input and weight
rearrangement costs. A complete worker must
also account for producing the new layouts.

Eight passes fully unrolled, with the inner loop
unrolled twice, yielded the first spill-free build
(dcx1, 226 registers). Compare placing the four
peer loads before the TMA, issuing them while the
previous multiplication is in flight, and moving
the TMA itself under WGMMA with a two-slot lead.
A remote read can take a significant fraction
of a K128 step. The goal is to gain 3% or more
on this kernel by avoiding the exposed load latency.

Both prefetch cases dcx5 and dcx7 compiled with
C7513. The next A was assigned to registers still
referenced by previous operations. Keep the four
current vectors live until their warpgroup wait,
leaving ptxas room for the second physical bank.
Also test priming two slots and replenishing
each at release (dcx10..11).

In the first timing sample both resident groups
remain behind. Add a cycle and global time sample
from thread zero of each block after every pass,
with no synchronization introduced by the probe.
Compare the ordinary and boundary durations to
estimate the fraction of time to recover, and
whether changing the allocation of side work
could plausibly close the gap.

## Results on 2026-12-18 UTC

See [the common table and commands](residentpair.md)
for full GPU details, correctness tests, methodology,
throughput and cycle timings. The straight loop
dcx0, partially expanded dcx2 and alternate phase
dcx3 had stack frames of 136, 240 and 136 bytes.
Expanding all eight passes gave dcx1 with 226
registers per thread, no spill or serialization.
dcx4 puts the peer loads before the TMA, dcx6
puts the TMA under the current matrix group.
Both use 226 registers. dcx8 and dcx9 prefetch
the peer values after the current group, holding
both banks live to its wait. They use 244 and
241 registers respectively. dcx9 also shifts the
TMA under the active group. dcx10 and dcx11
replenish the slot at release, without and with
the second A bank, using 228 and 245 registers.

Averaged over six paired observations per test,
dcx4 was down 15.087%, SE 0.550, compared
with the two ordinary products. The corresponding
loss of dcx1 was 25.316%. The best alternatives
were close to dcx4. The dcx9 probe was at 43,429
cycles per pass. The first of the eight passes
takes about 49,732 cycles, but even the second
takes 41,316. The arithmetic minimum is 32,768.
A higher sustained clock did not close the gap.
The timing samples cannot separate the effects
of all the input and synchronization costs.

Reverted. Keep the separate ordinary products.
The extra register bank helped, but this design
fell well short even before the repacking cost.
