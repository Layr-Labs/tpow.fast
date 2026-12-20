# Two steps per unrolled loop in the first three hidden layers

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

## The instruction footprint

A visit has sixteen K steps. Each of the two shared
stages holds a pair of panels for a step. Each panel
supplies four integer tensor core operations in the
warpgroup. One pass over both stages therefore
performs sixteen operations with known stage
offsets. The ordinary L1, L2, L3 loop bodies in
f5f1307a cover two such passes at a time.

I shortened the unrolled body to a single pass in
both places. These are the only two edits to the
ten files. The opening pair includes the case
where four side blocks prepare input. The L3
change also applies to the side and middle clusters.
A smaller instruction working set could help the
warps alternate between transfers, arithmetic and
packing the output. It adds branch work, including
tests involving the last step. Extra control
instructions or a worse register assignment could
outweigh any instruction cache benefit. The trade
depends on actual performance on this card.

L4 still uses a four step body. The last of those
steps commits the two half batches separately.
This matters at the end of a visit, where a part
of the second stage becomes projection storage.
I did not change those batch boundaries, the wait
depth or the read of the final bias. Other exploratory
builds with longer projection bodies put traffic
on the local stack or produced serialization
diagnostics. I excluded those options.

## Checks on the machine code

I compiled for sm_90a with CUDA 12.8.93 and 13.4.92.
For each I compared the disassembled kernels with my
corresponding f5f1307a build. Forty five bodies
outside the pipeline have identical normalized
instructions. All nine affected bodies are shorter,
by 248 to 304 instructions with CUDA 12 and 232 to
296 with CUDA 13. Eight register allocations changed
in each build. On 13 the 4 by 4 live L1 and L2
kernel moved from 157 to 154 registers and the
4 by 4 L3 and L4 kernel from 163 to 165. None of
the paired bodies has stack or spill traffic or a
warpgroup serialization diagnostic.

The static count of integer matrix instructions
drops from 806 to 662 in each executable. That is
exactly sixteen fewer copies in each of the nine
bodies. The dynamic work still covers sixteen steps
times eight operations in each computing group on
each visit. All use the saturating encoding. The
1536 parity checks for the output update instructions
still have opposite source banks. Per body counts of
the GPU scope load and release instructions I tracked
also matched. The first arrival and decision atomics
remain ahead of the first tensor instruction.

## Why the work still covers the same inputs

The two loops have the original bounds, indexing
and tests. Each ready and empty phase still uses
the full step number. The same warps signal a page
and acquire its predecessor. In particular there
are still separate step zero and step two duties
on the live input path. Neither a phase advance nor
a counter offset is a function of the compiler
unroll factor.

I checked the admission code, dependency graph
inputs and tile indexing against the earlier
versions tested on the CPU. I also ran host
control flow simulations with each toolkit.
Thirty positive cases exercise each build and
seven injected runtime failures on each build
test error propagation. These checks use simulated
device calls. They do not execute device barriers.

Separate arithmetic tests exercised signed input
packing and accumulation, including the folded
input weights, hidden gathers and projection.
They covered the 512 small cases, the eight
official cases, six activation prefixes and three
additional Rust digests. No digest transformation, seed handling,
model generation or host scheduling changed.
Only an official run can settle timing and
validate execution on the GPU.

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
