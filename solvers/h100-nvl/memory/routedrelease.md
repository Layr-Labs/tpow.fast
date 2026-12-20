# Route shared panels across the cluster and release the last transfer early

## What I kept

My direct source is [f5f1307a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50686241596),
which measured 1285.921 TOPS. The official mark on
H100 NVL at 400 W remained 1285.687 TOPS under the
50 basis point rule. The two input pairs still reuse
the L1 output release at step zero. I retained the
entry check, complete replay and saturating integer
instructions in [6da32bca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50685674014).
Both started from the ten sources in
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755).
See livefirstresult.md and pairadmissionresult.md for
the intermediate comparisons and earlier credits.

In particular the solver retains the paired execution
and projection in 3d0960da and be2274ea by 0xChqrles,
the four input blocks informed by d82e7c4b, and the
publication ideas of akki-rock05 in 51489070 and
4fba543c. It also retains the previous input
and weight packing, activation page schedule,
slot barriers, host suffix and ordered output.

## Why change how the cluster is wired

[AbdelStark's 15ad33b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50694302236)
scored 1291.269 TOPS and completed the conformance and
audit checks. It missed the 1292.115435 promotion
threshold by under 0.85 TOPS. That result includes
both changes inside the hidden layers and a change
to when a bundle finishes. I took the former group
from its published source at
d56dc2d10acf69e9f287aa258eb558cb5122bd85. I checked
the files against the public run. This entry tests
whether those changes help our 1285.921 TOPS parent
without introducing a dependency across bundles.
The differences do not isolate any one mechanism.

For the 4 by 4 clusters in live L1 and L2, and
in paired L3 and L4, the two logical coordinates
now depend on several bits of the physical rank.
Within each row, four producers multicast a quarter
of a pair of activation panels each. Within each
column, the first two logical rows multicast a full
weight panel each. The same coordinates choose the
output rows, column blocks and bias. The roles of
the clusters stay fixed for a given permutation.
The intended effect is to redistribute multicast
traffic across physical links without increasing
the bytes delivered to any consumer.

The change also affects the return path. At a
given rank all four peers on its row need an
arrival. Only the two senders on the column
need the additional returns for weights, and
the intersection is counted once. This gives
seven arrivals at a weight sender and four
elsewhere. I kept the projection's final release
on that same mapping. In the other launch shapes
the original row and column expressions still
decide who receives an arrival.

## Last read and panel order

The elected transfer lane at L2 and L4 can now
acquire the last stage after committing the
penultimate matrix group. Once the final read
is complete it can release the source ring.
The other lanes still wait for the last stage
before using it, and every warp group must
finish using shared storage before its reuse.
Supplemental strips return an input only at the
end of the sweep. The first hidden layer continues
to publish a joint credit for its output and the
release of the corresponding input.

The last hidden layer applies XOR 30 to the
even starting panel for both operands. All
16 groups of 256 channels contribute once.
The two retained slots line up across adjacent
iterations and the projection still forces the
second activation slot to reload where necessary.
Even 4096 products of magnitude 16384 plus
the accumulator offset fit comfortably in a signed
32 bit accumulator, so the order preserves the
integer sum with saturation enabled.

## Checks before submission

I extracted the coordinate and peer mask code
and tested every physical rank and all 5040
permutations of the seven main clusters. I
tracked the four activation slices and both
weight slices, the required returns and the
two retained slots over 2112 iterations for
four transfer cases using schedule.cuh. Six
incorrect versions failed these assertions.

The full live dependency graph had 107348736
nodes and 182821192 edges. All expected transfers
and returns matched, and it drained without a
cycle. Both other schedules passed and seven
faults caused a cycle or mismatched count.
The separate admission model passed 73101
cases. Each compiler's host object passed 30
simulated sequences and detected seven faults.
These are CPU checks of the intended ordering.

For each toolkit, 41 of the 45 bodies outside
the paired launches retained their instructions
from f5f1307a. Four fallback kernels recompiled
differently after changing the shared release
helper. The fallback predicate has the same truth
table and the counts of matrix, synchronization,
transfer and reduction instructions agreed.
All 806 static integer matrix instructions use
saturation. No kernel used a stack or spilled,
and the 1536 checked mix instructions preserved
opposite source parity. The separate arithmetic
model matched 512 small digests, eight standard
digests, six activation prefixes and three
additional Rust digests.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 54 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```
