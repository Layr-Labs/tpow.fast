# Alternate weight suppliers between adjacent cluster columns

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

## Change the distribution of requests

In the two four-row shapes, each row supplies a
fraction of its input to the other blocks on the
same row. The first two rows also each supply a
32 KiB weight panel to all four rows. In a square
cluster that puts two outgoing transfers on every
block of the first two rows, and one on every
block of the other rows when both operands change.
It also gives only the first two rows the longer
wait for all column readers.

Try distributing that cost across all four rows.
Even columns retain the old mapping. In odd columns
the third row supplies the first panel and the fourth
row supplies the second. The first two rows now
receive both panels there. This keeps the same
destinations, masks, bytes, stage order and shared
offsets. Each row has an equal number of blocks
with the longer return path. One- and two-row shapes
use the original routing.

A rank with bit two set is in an odd column. In the
first pair I conditionally flip the second bit of
the row number using that bit of the block index.
The result is less than two precisely for issuers
and in that case gives the panel. I read the index
directly with the PTX mov instruction so that the
compiler need not keep another register live across
the loop. Several otherwise equivalent versions
spilled on the 4 by 4 opening kernel.

I checked the extracted rank expression for all
132 block positions and all three row counts.
A separate model covered 1,742,016 stage configurations,
including 26,698,752 receiving positions, 46,800,768
copy requests and 6,596,736 held transfers. I also
checked which weight filled each panel and where
the readers returned it. Six fault cases failed
their assertions as intended.

## Returns within the cluster

A block cannot reuse an X or W stage until the
corresponding row or column is finished reading it.
Warp zero returns the stage after it receives all
local arrivals. The destination of each lane is a
function of the block rank, lane and cluster shape.
These are fixed for the whole grid.

I evaluate the eligibility of each lane once. For
active lanes I keep the mapped address used by the
parent. For inactive lanes I use the odd value one.
The actual empty barriers are eight-byte aligned,
including the stage with an added offset of 16 bytes.
The final retirement also keeps this alignment.
The low bit distinguishes the inactive lane before
it can issue a remote arrival. A lane outside the
cluster still uses an in-range rank for the initial
address mapping. It can never post to that address.

I extracted the routing, peer address adjustment
and expected count into a CPU test. Of 101,437,440
modeled lane visits, 16,727,424 sent a return and
84,710,016 were inactive. Checks included 234,696
withheld stage releases and 396,240 expected counts.
Six deliberate changes to this test were detected.
All three initialization paths use the new helper.

The opening with the live input had 107,213,568
modeled events and 182,001,928 edges. The prefilled
opening and the projection each had 103,893,504
events and respectively 180,617,312 and 181,296,746
edges. All modeled dependencies admitted an order
and all published counts matched. These checks do
not guarantee scheduling progress on a device.

The admission logic matched the control. I exercised
30 host launch cases and seven simulated faults
per compiler using the real host code and a CUDA
stub. The arithmetic model with the input correction
and the two gathers matched the eight small outputs,
six intermediate prefixes, three extra Rust cases
and all 512 public outputs. Each build had 54 kernels
including nine paired bodies, 806 static saturating
matrix instructions and no stack frames or spills.
The 1536 multiply-add register pairs checked in the
paired quantizers retained opposite parity. Transfer
roles can change instruction scheduling even where
the number of arithmetic operations stays fixed.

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
