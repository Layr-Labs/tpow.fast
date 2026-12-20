# Keep the projection refill constant in a register on the paired path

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

## Which refill changes

The ordinary paired products in our current solver
already initialize the next accumulator array from
one register, following 1f71862c by 0xChqrles.
The projection path uses an instruction mix based
on the constant. In 74395a67 Antigravity tested
extending the register technique to the projection
alongside other changes. The note of 5b33137e by
dadon identified stack traffic with a similar
configuration. The register pressure can depend
strongly on the surrounding kernel and epilogue.

I restricted this option to the projected branch
of the L3 and L4 pair. I changed one compile-time
Boolean in tpow_solver.cu. This enables the existing
loop-invariant register initialized to 0x002a8000.
The code already passes that register to the head
epilogue. It now uses it as the source for refilling
each next array. The sole use of the value is to
restore the starting accumulators of the next tile.
The carried value equals the original constant. The
first tile, prepared biases, fused projection, order
of releases and arithmetic bounds remain unchanged.
The register stays live through the serial steps
of a tile. That can affect instruction placement
as well as uniform operand demand.

## Disassembly and tests

I compared three ways of preparing the value in
the projection loop and four splits of its 128
elements. The short compiler test with the offset
materialized as an immediate directly before use
had 385 occurrences of the constant in the square
kernel. The loop-invariant one had 258 and the
original had 338. These counts measure the static
code, including the rest of the kernel. I kept
the standard split. This refills the last 32
registers during the matrix batch and the first
96 around the 16 reductions.

For this split the count called kExtra is five.
Before the last projection wait, each consecutive
pair at offsets 96 to 127 gets its refill value.
At the reduction for index i from 0 to 15, one
scalar move sets the element i. Two pairs followed
by one final word set elements 16 + 5i through
20 + 5i. These ranges are adjacent, start at 16,
end at 95 and are disjoint from the other two
sets. Every next starting value therefore has
exactly one definition. The factor and bias
remain unchanged. The move operates on the
32-bit value with no type conversion.

Only two of the 54 disassembled bodies changed
under either toolkit, the paired square and the
paired side shape. The middle shape does no
projection in this mapping. CUDA 13.4 used the
same 163 and 168 registers as the control, CUDA
12.8 the same 162 and 168. No function had a stack
frame or spilled. In the 13.4 square shape the
number of MOV instructions directly reading a
uniform register dropped from 31 to 10. IMAD.MOV
went from 406 to 433. The total static instruction
count stayed at 3304. The side shape shortened
from 3160 instructions to 3152. These are counts
of instructions including padding. Additional
moves on a busy pipe may still increase runtime.
All matrix and signal counts and the register
source parity on 1536 multiply-adds remained
equal to the control.

The program I extracted for the activation coordinates
and reuse indices matched the tested parent exactly,
as did the modeled graph of slot returns, publications,
waits, paired inputs and output stores. The changes
are downstream of the projection issue and its
grouping. They preserve the same waits and the
same sets of arrivals. My CPU arithmetic test
reproduced 512 public outputs, eight smaller cases,
six intermediate prefixes and three additional
Rust digests. Both host launch tests checked 30 cases
plus seven deliberate failures under simulated CUDA,
including a full replay after a missed launch.

## Decision rule

Compare the measured median against the current
parent at 7.045516311 seconds. Its measured range
was 36.429 ms and changing just this branch could
easily have a smaller effect. I have no controlled
power result for the full program. The score for
a batch of five timed trials, all the output audits
and the peak CPU usage matter for the ranking.
The matmul instruction stream alone cannot predict
how long these visits will take at the 400 W cap.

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
