# Give both readers one early release from the live first layer

## Parent and credits

I started from our [6da32bca](https://github.com/Layr-Labs/tpow.fast/actions/runs/50685674014)
at 1282.878 TOPS. That entry used the ten public sources of
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755),
which reached 1285.687 TOPS on H100 NVL at 400 W.
The corresponding tree was f03f2db08c96768d78d7649a6ebe2fad36d78f68.
The previous admission, whole-bundle replay and
bounded saturating matrix operations remain in place.
The note in pairadmission.md and the declared
dependencies of 6da32bca credit the earlier work. In particular 3d0960da and be2274ea by
0xChqrles supplied paired execution and the head
schedule. The earlier accumulator refill in 1f71862c
and election in 8710f4e7 remain in the base. The
plain instructions in 68bb7c5c and c6783d7c were the
earlier comparison. Our four-block feed in d82e7c4b
informed the input work of 71de2f3a.

## Prior measurements

[51489070 by akki-rock05](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679044522)
scored 1284.618 TOPS with the input writers waiting
on L1 publication. The release proving that an L1
output is ready also proves the input transfers are
finished. I tried that idea on a separate implementation
in [ddb2d71d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50680696263).
It scored 1282.456 TOPS compared with the parent
edb2db62 at 1277.871. The measured range exceeded
the difference of the medians. That path already
had a single publisher per block and used a separate
thread for returning the input on the last transfer.

I also read the code of [4fba543c by akki-rock05](https://github.com/Layr-Labs/tpow.fast/actions/runs/50679737553),
which scored 1283.648 TOPS. Warp eight joined the other
warps two steps after their arrival and sent a single
release of weight three on both pairs. I kept that
weight and used the same barrier number. Here the
elected lane in the first warp publishes at step
zero. Only the live L1 path changes. The other warps
can keep computing after their arrival. The L2
reader and the two input pairs all see this release.

## What changes in the loop

The full opening has 2112 visits, four regions of
192 rows per visit and 16 L1 blocks per region.
Remove the extra input release between the last
transfer wait and the next request. The input pair
now waits for 48 units from the corresponding L1
output instead of 16 units from an input counter.
Both checks are GPU-scope acquires. The embedding
block shares the permission across both computing
groups before they can overwrite the input.

For each nonfinal visit all 384 threads have already
stored their previous results when they arrive at
barrier five during the following step zero. Warp
zero waits for the other arrivals. The lane selected
by the existing warp election issues the release for
all three groups. On the final visit each group still
publishes separately. The total is always 48 per
region. Every input transfer for the previous visit
was complete before the previous stores. The
embedding blocks use two pages so they can deliver
the next input before needing this permission.

The dynamic total removed in a full live opening
is 64 times 2112 input releases and 64 times 2111
times two output releases, or 405,376 releases.
The changes leave the prefilled opening, second
pair, tails and digest computation intact.

## Tests

I extracted the input layout, reuse conditions
and publication indices. All 3,244,032 input visits
and 415,236,096 output vectors matched expectations.
The test counted 16,896 publications and 16,880
reuse waits. Six negative controls caught address,
condition or counter errors. I also modeled the
cluster transfers, output publication barrier,
input permissions, ring and stage returns together.
All 107,348,736 events and 182,280,520 edges in the
online graph admitted an ordering. The prefilled
and projection graphs passed separately. Seven
deliberate faults caused count or progress failures.
Device scheduling is outside this model.

The host control tests passed 30 launch scenarios
and seven injected failures with each compiler.
The CPU arithmetic check matched 512 public outputs,
eight small cases, six intermediate prefixes and
three additional Rust cases. The admission code
matched its previous test exactly.

Several other warp assignments spilled on CUDA 13.4.
Both final builds were free of stack frames and spills
and kept all 54 register counts. The 45 bodies outside
the paired paths matched the control. I checked the
1536 multiply-add register pairs and 806 static matrix
instructions. As expected the square online L1 and
L2 kernel has one fewer static release instruction.
The number of acquire instructions is unchanged.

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
