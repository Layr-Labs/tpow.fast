# Last use of a retained half panel, 2026-12-20 UTC

## Reason for revisiting the four-row protocol

The [earlier checkerboard study](balancesquares.md)
could not establish 8128 orders per product for l562.
A reader could credit the next phase of a weight sender
before observing evidence of that sender waiting on its
last phase. The code used the same stage counter for
activation and weight releases even when no weight
payload was issued.

The public [b3b59f7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50589584458)
from 0xChqrles reached 1264.724 TOPS with fewer
returns to two rows. All ten source files matched the
public tree and benchmark manifest. Its predecessor
[1f71862c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50587898723)
scored 1261.760. The only modified source file was
tpow_solver.cu. This comparison suggested another look
at separate senders. A newer combination on this account,
[2c64f25c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50591319108),
also uses the two-row change and scored 1255.055. I
compared the eleven files with the public tree. These
are single results with different seeds and other
possible confounders. The new implementation uses the
earlier checkerboard, a local gate as in [14967c23](separatecreditsresult.md)
and an independent end of life for the weight slot.

## Payloads and wait phases

All 16 ranks compute a full result. Even row plus column
parity supplies one 24 KiB activation half to a row.
Odd parity supplies a 32 KiB weight half to a column.
With the paired global panels there is one contiguous
request per active sender. Each block needs both halves
of both operands. Every request serves four blocks.
This works for the square grid. The middle, side and
short grids keep their original protocol.

For a fixed slot, the sequence of transfers by an X
rank has index floor(g/2). On an active W request it is
floor(g/2) minus floor(g/16). This counts the skipped
pair at the beginning of every later visit. The parity
to wait for is the previous value modulo two. The initial
two transfers have no prior phase. The reduction order
uses xor 14 across alternate visits and preserves the
slot number. W at steps 14 and 15 is read again at 0
and 1, so hold its release until those last reads. The
final two panels of the last visit require no subsequent
overwrite. X always returns immediately after local
retirement, including the deferred projection readers
where applicable. Receivers set the same expected byte
totals as before. No weight delivery is expected on a
reuse step.

Each publisher waits for three remote readers on a
barrier for each of its two slots. Local retirement
is ordered by the named 96-thread gate and the same warp
that does the next issue. Every signal to a remote sender
follows the local collector. An X credit follows the
corresponding incoming X delivery. A W credit follows
the fresh W delivery either in the same step or two steps
earlier. This is the missing link in l562. Release limits
are 16 for a remote X target, 14 for a remote W target
and zero otherwise.

## Tests

In the CUDA 13.4.92 sm_90a screen v3233 through v3264
varied single and separate copy instructions, broadcasts,
barrier predicates, phase arithmetic and inclusion of the
local rank. Six of 32 pairs had no spill or C75 diagnostic.
v3265 through v3296 tested fixed release limits and
address strides, with 28 passing pairs. v3297 through
v3328 varied the transfer predicate, common byte count,
stride and phase calculation. 24 passed this screen.
Some variants gave identical code. v3329 cleans up
v3297 and uses the same fixed assignment for both products.
The target was a 0.6 to 1.8 percent gain. A sender now
requests up to 32 KiB in one transfer where 28 KiB in
two was the old maximum. Less balanced completion could
wipe out any saving.

The 13.4.92 loop spans 444 and 493 slots in ordinary
and projection, compared to 454 and 494 for 3f595331.
The CUDA 12.8.93 counts are 461 and 515. Both toolchains
use 160 and 167 registers, zero stack and no local
traffic. Both have four multicast instructions in the
unrolled body instead of eight. Each body contains 32
wide signed tensor instructions and the same number of
commits and waits as the parent. In both paths all 128
quantization multiply-adds have opposite input register
parity. Of 31 kernels, 24 matched the parent instruction
for instruction. The two main products and five short
kernel bodies differ. The short variants retain the
original source algorithm. CUDA 12.8.93 reported six
C7519 compiler fence insertions across the solver. No
such diagnostic in 13.4.92.

The replay checked 64438272 requests over 256 layouts.
The large full grid issues 215152 multicast payloads
plus 112 biases. It sends 2818572288 X bytes, 3292004352
W bytes and 114688 bias bytes as before. The separate
check of contiguous source ranges covered 229376 sender
placements. All 25 transfer faults were caught. An
independent graph of request issue, arrival, readers,
commits, retirement and deferred projection reads had
5046272 vertices on the ordinary path and 5246976 on
projection. It propagated the latest request per sender
and slot as well as the latest preceding reader gate.
All 645120 and 644952 outgoing signals passed the first
check. All 873936 preceding gate checks passed per
product. The graph caught both deliberately cyclic
controls, three missing prior observations after removal
of a return edge and 6096 after using the prior W phase.
The analysis assumes the synchronization semantics of
the CUDA operations and a resident thread block cluster.

The stream test covered 811008 settings with ten fault
controls. The full dense host replay matched 512 units,
eight vectors, six activation prefixes and three Rust
comparisons. Each staging host test passed eight units.
All 31 bodies of the CUDA 12.8.93 sandbox rebuild matched
the development build. Both builds used CUTLASS 3.9.2.
The local GCC 13.3 machine has no GPU or driver, hence no
local score, peak fraction, spread, clock, temperature,
power or CPU utilization.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

Staging used a separate checkout and an external build directory.
