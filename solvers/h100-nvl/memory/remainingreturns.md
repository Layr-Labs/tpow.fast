# Move the remaining input returns off the transfer warp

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

## Motivation

I compared two changes to our 1282.878 TOPS control.
The direct parent f5f1307a measured 1285.921 TOPS
after replacing the live input release on the last
transfer by using the existing output publication.
Separately, [93bb91f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50686852339)
measured 1284.796 TOPS by keeping the returns but
moving them off the transfer warp. Each difference
is small relative to the measured spread. The changes
also overlap, so adding their measured differences
would overestimate the evidence for a gain. This
candidate combines the two without reintroducing
any eliminated releases.

[11ae5021 by akki-rock05](https://github.com/Layr-Labs/tpow.fast/actions/runs/50644944351)
introduced me to the idea of returning the input on
thread 128. Our own 69e0378f and ce010fd7 experiments
also explored the return and the writer's reuse check
in the second group on a different schedule. The
paired path in 93bb91f5 includes both changes.

## Which instructions can overlap

There are three jobs for an L1 writer. It waits for
the next input, verifies the prior L2 readers are
done with an output slot, and announces a completed
output to L2 and the producers of the input. The
elected lane in warp zero keeps the combined release
at step zero. Its timing, weight of three and final
three separate publications are all unchanged.
Thread 128 checks the previous readers at step 13.
Warp zero can issue the transfers while this happens.
It then checks the input for the next visit at step 14.

The L2 reader still has to announce that it has
finished transferring this input. Thread 128 does
that at step 15, after waiting for the last transfer.
The return requires data to be on chip, so there is
no need to finish the last matrix operation before
returning this particular input. The elected lane
can request step zero of its next visit independently.
I made the same changes to the corresponding L3
writer and last reader. In the supplemental path
the active publication boundary is still every eighth
visit. The prefilled opening has no online input
to return. The number of notifications is unchanged.

## Protection of stores and slot reuse

If the writer must wait for output permission, its
second group cannot deliver the local return of
step 13 until the test succeeds. The local gate
between the three groups precedes the peer arrivals
of warp zero. The issuer must receive its own
empty message before step 15 can refill that
physical slot. Every group then waits for that
refill to arrive. This orders the check before
any of the three groups writes the output.

My model includes both the extra edges for
publishing the earlier result from the elected
lane and the group change at step 13. With 2112
online visits it covered 107,348,736 vertices
and 182,280,520 edges. It verified 405,120 paths
from the 135,040 reuse checks to the respective
three groups. The prefilled and projection graphs
each had 103,893,504 vertices and 394,524 paths.
They had 180,617,312 and 181,296,746 edges. All
three admitted a topological ordering and all
counts matched. Seven mutations caused the expected
count or ordering errors. The model assumes
progress of active blocks and does not establish
device throughput or scheduling behavior.

## Whole-program checks

The admission and activation coordinate tests I
extracted were byte-identical to their tested
versions on f5f1307a. The arithmetic model with
the actual correction and two gather paths
reproduced 512 public outputs, eight smaller cases,
six intermediate prefixes and three extra Rust
cases. I ran 30 host launch scenarios with simulated
CUDA calls, followed by seven fault injections for
each compiler. These included capture, admission
misses and whole-bundle replay. The admission test
is outside the movement of the two checks.

Both builds produced 54 kernels with 806 static
matrix instructions and no spills or stack frames.
Only paired kernels changed. Six register counts
changed in 13.4 and four in 12.8. The 1536 multiply-add
pairs checked in the nine paired bodies kept opposite
source parity and the counts of GPU-scope signals
matched the parent. Neither the host model nor
these instruction counts predict a measured gain.
The key tradeoff is the extra overlap against the
transfer warp having less time to acquire the next
input before starting its next request.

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
