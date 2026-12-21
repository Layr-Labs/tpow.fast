# Selecting the last two side blocks

2026-12-20 UTC

## Reason to test a joint launch

The public source of 3d0960da by 0xChqrles uses a six-entry
table to map the side pairs. It can choose which pair
shares the role of the four square clusters. The current
solver uses three grids in the first exchange and four
in the second. Its final two blocks have their own launch.
The fourth grid lets the compiler see at compile time
that these two blocks are the only projection readers in
the side group.

I tried bringing these blocks back into a single launch
of twelve, with the goal of testing six placements at
setup on the same budget as the other placements. This
would remove one dispatch and give more control of which
clusters hold each 16 MiB weight set. A benefit depends
on how strongly repeated weight reads depend on location
and whether this can be done without increasing the cost
of the inner loop.

## What failed

The first eighteen variants combined three role encodings
and three forms of dispatch with each of 3302f964 and
5da2634a. I tested a rank computed from one scalar, a
specialized side job built from that rank, and a table
of six bytes. The target pair takes role 5. All remaining
pairs are assigned roles zero through four in order,
preserving their rank within a pair. The projector branch
can use the first-product flag or the computed rank, and
its job can also be constructed directly for that case.

The CUDA 13.4.92 sm_90a probes all needed local stack.
For example the first version from 3302f964 had a
56-byte frame, 96 bytes of spill stores and 140 of spill
loads in the mixed projection entry. The opening kernel
remained clean with 167 registers. Constructing the
projection job directly from the first-product bit in
the single-byte table version also required the 56-byte
frame.

A second set of 22 probes included one or two out-of-line
device calls, either K-loop unroll four as before, or
unroll two or one. Several out-of-line versions triggered
a compiler warning about serialization of matrix operations
through the function boundary. Even the direct unroll-two
version from 3302f964 needed 28 bytes each of spill stores
and loads with a 32-byte frame. None of these candidates
justified a ranked run.

Keep the separate projection launch. The next test will
measure the cost of the seven-cluster placement using
actual paired matrix products during setup, keeping the
last two side blocks separate. No device performance
measurements were taken for these compilation tests.
