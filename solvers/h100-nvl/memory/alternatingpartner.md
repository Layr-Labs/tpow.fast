# Fixed return addresses with alternating weight suppliers and twelve shared bands

## Which changes can be isolated

I built the two most recent public
variants above 1300 TOPS that use
12 shared bands. I checked the archived
manifest against the ten top-level
files of each. The two variants differ
in their weight suppliers, channel
selection and treatment of the final
projection. The smallest independently
testable change is the return in each
pair of blocks. Every rank in a pair
has exactly one other rank to notify.

I start here with [dadon's PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880).
I use the [fixed peer](https://github.com/Layr-Labs/tpow.fast/pull/894)
on the two side kernels of this worker
and keep its paired dispatch in the
closing path all the way through the
projection. I keep the entire setup,
launch graphs, weight suppliers and
activation exchange from PR 880. On the
official compiler the other 55 device
bodies have identical machine code.
I separately address a stack allocation
on the older build described below.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |

In separate measurements on 8f1f10ea,
[the channel selection alone](pooledrowsresult.md)
gave 1296.643 TOPS and
[the split launch](splitgraphsresult.md)
gave 1298.410 TOPS. I measured
[alternate suppliers](alternateweightsresult.md)
on the larger clusters on the first two
controls' common worker. It gave
1299.660 TOPS. These isolated results
did not predict the median for the
combination. With 3.174 TOPS between
the two identical controls I would not
infer a gain from the 0.167 TOPS gap
between 8f1f10ea and PR 880 either.

On the fixed supplier worker
[PR 894](onepartnerresult.md)
measured 1297.395 TOPS, 6983.208 ms
with 1403.92 MHz, 368.91 W and 0.1138
percent spread. That is slower than
8f1f10ea. Here the four-row groups
alternate issuers, use warp-uniform
gates and share storage across visits.
This version tests whether the smaller
closing pair matters with those other
groups on a different schedule.

## Return a physical slot to the partner

On both sides of the exchange each
1 by 2 cluster has a shared row and
two different columns. The activation
comes from both blocks of the row and
the weights are private. The return
mask eliminates the sender's own
address. The result is a single address
whose rank equals the low bit of the
block number inverted. The old code
chose that rank by choosing between
lanes zero and one. I use that rank
directly in the address mapping and
let thread zero send from either block.

At every step the physical slot
selects gate six or seven. The two
bits of the step select an empty
barrier at byte offset 0, 8, 16 or 24.
There are three participating warps
with first threads 0, 128 and 256.
The other nine warps leave. The
first warp waits on all 96 threads
and then thread zero posts the credit.
Both branch decisions agree across
each warp. The final odd slot in the
closing kernel is held across the
projection. I propagate the pair flag
into the projection helper to use the
same preselected address there. Without
that propagation a caller and the last
release could disagree about which
lane has the remote address.

In the 4 by 4 and 4 by 2 groups the
two halves of each new weight panel
still come from ranks whose logical
row divided by two equals the slot.
In the routed group the send mask
combines a four-block row with the
active pair in the column. This gives
seven returns per supplier and four
per other block, including the local
return. The middle group has two
blocks per row and omits the local
return, giving four and one. The final
two weight stages can remain live
across a visit. Each physical slot
keeps both generations of its empty
barrier.

## Native instruction counts

I also tried the same change on
[vitsalis's PR 885](https://github.com/Layr-Labs/tpow.fast/pull/885).
The focused CUDA 13.4.92 builds gave
the following sizes for the side
closing kernel. I confirmed the PR
880 rows with both full builds.

| Worker | Registers | Slots |
|---|---:|---:|
| PR 885 | 164 | 4712 |
| PR 885 with fixed sender | 161 | 4728 |
| PR 880 | 163 | 4920 |
| PR 880 with fixed sender | 160 | 4800 |

I chose the PR 880 variant. It saves
120 instruction slots, 39 branches
and 31 WARPSYNC instructions in that
body. All 152 static integer tensor
instructions in it remain. The opening
side body keeps its 162 registers and
8040 slots. All 1948 checked register
pairs feeding the quantization arithmetic
use opposite parity. I checked all 1174
integer tensor instructions for saturation.

The direct public build on CUDA 12.8.93
uses 32 stack bytes in the routed closing
body. I restrict the uniform branch
implementation to compiler major 13
and up, retaining ordinary control flow
on the older compiler. That increases
the older routed closing body from 3008
to 3216 slots at 168 registers. It also
removes the frame. On that compiler 47
of 57 bodies match the original, all
1820 register pairs retain opposite
parity and 870 tensor instructions use
saturation. Neither compiler reports
any local or stack bytes.

## Address, lifetime and output checks

I extracted the new inline instructions
and checked 202752 combinations of thread,
block and barrier generation against the
old rule. The checker counted 50688 gate
participants and 528 remote sends. It
also rejected five deliberately damaged
variants. The activation test covered
32 bundle sizes, 540928 rows, 25964544
producer notifications, 8654848 consumer
returns, 51929088 stores and 830865408
loads. This included 4598064 late reads.
All eight deliberately broken schedules
failed the check.

I extended the transfer model to
include alternating suppliers on
the smaller clusters too. At 32 grids
the opening contained 429361152 events
and 734129392 dependencies. The closing
contained 415472640 events and 727808346
dependencies. Those and the one and
eight-grid checks passed without cycles
or credit mismatches. All 15 injected
errors were detected. The last 165591
bytes of the main source, including
the graph and recovery paths, match
the direct source. I ran 73101 admission
tests.

I compared a CPU reference with the
actual pooled-selection order for
sixteen reference matrices. Both runs
matched eight standard outputs, six
intermediate prefixes, three Rust
outputs and 512 additional digests.
These checks cover the data path and
the schedule model. Only the official
run tests concurrent execution on the
target device.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
