# Which warp returns the buffer credits

## Hypothesis before changes, 2026-12-18

The regular 4 by 4 and 2 by 4 products use one
warp for both global transfer issue and the last
local arrival for each shared slot. While waiting
for other groups it cannot start the next issue.
The turn case in [frontier.md](frontier.md) moved
only the last release in a two-row product. Check
the newer four-row products by changing which of
the three warp groups returns each of the two
sets of credits throughout the 16 stages. Leave
the transfer warp in its current logical group.
The target saving of 200 cycles would be about
0.4% per ordinary layer at constant frequency.

Every branch must use warp zero within the group.
On the final stage of the projection only this
warp knows the asynchronous reduce has finished
reading its source. Use one barrier for the even
stage and one for the odd stage, each with
exactly three participating warps. Keep the peer
rank, multicast and arrival sets unchanged.

Also compare rotating the roles among physical
warpgroups. Every warp retains its original
activation and projection fragment. Change the
group issuing the transfers, the group delaying
its release until after the next issue and the
last group through the stagger. The waited-on
activation range for staging W5 must follow that
change. The physical lane that loads those
8192 bytes and publishes the local ready barrier
must be the one whose panel has retired. Check
whether the second physical group can receive
the same responsibilities as the third while
using the original release schedule. Reject any
variant with an unsafe dependency, a spill or
a mismatch.

### Static checks

`g++ -std=c++17 -Wall -Wextra -O3 -Itg12 roles39.cpp -o roles39 && ./roles39`

The three-tile dependence test passed all
324 combinations of shape, roles, release
warps and projection. It visited 1,617,408
events with 5,300,100 dependencies, 808,704
peer credits and 2,207,088 checks of staging
space. This covers the wait for the other
warpgroups before returning a credit, the
delayed first credit, both parities, waits
for data from all peers and step 15 of the
projection. Actual forward progress still
needs a test on the GPU.

Build bi1 through bi8 with the two release
groups (1,0), (2,0), (0,1), (1,1), (2,1),
(0,2), (1,2), (2,2). In order, bi9 through
bi13 try 021, 102, 120, 201 and 210 for
the three roles with the original credit
schedule. bi14 and bi15 use 102 and 120
with (1,1), bi16 and bi17 use 201 and 210
with (2,2). CUDA 13.4.92 on sm_90a gives
154 to 158 registers, no spills and no
C751 warnings. SASS for the main kernels
still has 32 IGMMA and six WARPGROUP.DEPBAR
for the ordinary product, 40 and eight for
projection, identical to the sx0 control.

### Device checks on 2026-12-18

See [issueorder.md](issueorder.md) for all
commands, telemetry and comparisons. Both
sets of variants were measured in the same
randomized order trials in the fixed set,
using 0124563 on an H100 NVL at 310 W, driver
570.195.03 with CUDA 12.8.93. Every bi entry
matched sx0 across all bytes of four new
activation outputs, and four new projection
buffers. Checksums matched on the additional
timing sets. The memcheck comparison with
bi1, bi5 and bi8–17 passed as well.

The best unconfirmed results for the
ordinary product were bi2, +0.436%, SE 0.381,
and bi1, +0.293%, SE 0.429. In the projection
the fastest were bi1, +0.328%, SE 0.177,
and bi16, +0.217%, SE 0.204. Follow up with
a new random input and 11 pairs of timing
rounds per product.

### Verdict on the assignment of credits

Keep bi2 for a second experiment on the
ordinary products. Its mean on a new data
set was +0.479%, SE 0.147, winning nine of
eleven pairs. The median relative gain was
0.561%. Only the release on the even slot
changes, from the first warp in group zero
to the first warp in group two. This includes
the delayed release after that group has
submitted the odd stage.

Revert the rest. The follow-up differences
for bi1 were −0.302%, SE 0.210 (ordinary)
and −0.218%, SE 0.115 (projection). In the
projection bi16 lost 0.421%, SE 0.144.
The next comparison should keep the main
code for the projection and compare complete
workers or check the cycle and time effects
of bi2 in a separate, longer test.

