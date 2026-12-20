# One operand per sender in the large full grid

## Hypothesis

The fixed parent 3f595331 scored 1257.295 TOPS. Each
of its square-cluster blocks supplied 12 KiB to its row
and 16 KiB to its column. All seven blocks in the union
had to return a credit before either copy could write
again. Retained panels still required all those returns.

The public 1264.724 TOPS run b3b59f7d by 0xChqrles
reduced the set of credits for ranks that only supply X.
It prompted a new look at our earlier checkerboard l562
in balancesquares.md. That experiment could not establish
all the required barrier orders when weight panels were
retained. In this implementation the lifetime of a W slot
extends until its actual final use. The full ordinary
launch needs 645120 remote returns, down from 1605632.
Every active sender issues one multicast. The risk is
that looser coordination or an uneven transfer size
has a larger cost than the removed signals.

## Schedule

Use the full-grid 4 by 4 paths for both the ordinary and
the projection layers. Each block remains responsible for
all 192 by 256 output elements of its tile at every visit.
The three wide tensor groups, the epilogues and the
projection weight staging retain their original ordering.
The middle, side and shortened grids keep their earlier
payloads, consumer masks and phase rules.

Let r be the rank modulo four and c be the rank divided
by four. Even r plus c assigns X to this rank. Each
row has one such publisher at c below two and one at
c above or equal to two. Each publishes one complete
192 by 128 strip of X. The other ranks publish W and
each column has one publisher in each pair of rows.
They send 256 by 128 panels. The two X and two W
deliveries fill the same 112 KiB stage as before.
Global and shared offsets use the same choice of half
and the existing swizzles. Every full main launch gets
the identical 2818572288 X bytes, 3292004352 W bytes
and 114688 bias bytes. There are 215152 multicasts
and 112 initial bias copies. On a stage with retained
weights, only X is sent. The largest cold request per
rank is now 32 KiB and some ranks send 24 KiB.

## Ordering

A stage slot is used twice at each interior tile boundary.
The last reduction steps 14 and 15 and the following
steps 0 and 1 address the same respective W panels.
Only the X part needs replacement. A W publisher
skips both issuing and waiting during those two retained
steps. Readers defer the corresponding W return until
after these steps. The projection operand and scratch
reuse the retired activation area and leave W intact.

The receive barrier always uses the stage count including
the bias on the first step. For each of the two empty
slots the X publisher uses the step number divided by
two with integer truncation. For W subtract the number
of completed tiles. This discounts the skipped request
pair for every boundary. Just the parity matters and
the implementation in sender_phase uses the low bit of
each term. The first pair has no preceding phase.

Each rank joins a local gate once per retirement using
one warp per group. The collecting warp is also the only
issuer for the next use. This retains the local ordering
idea of 14967c23. Exclude self from all remote messages.
An issuing rank receives three remote credits per fresh
use. For a transfer to a consumer the issuing rank has
already waited before delivery, and the consumer waits
for the transfer before completing its own local gate.
This orders new arrivals after the wait on the previous
phase, also when the credit for W follows the second
read. The final unreplaced weight pair needs no return.
The projection path retains the deferred last activation
return and the final cluster synchronization.

## Evidence

I screened 96 pairs of ordinary and projection builds
with CUDA 13.4.92, including variants with self returns,
different phase and offset expressions and one versus
two copy instructions. The selected 160 and 167 register
kernels have 444 and 493 slots in the four-stage region.
The parent used 454 and 494. Both CUDA builds retain 32
wide signed tensor instructions in that region and four
multicast instructions each. CUDA 12.8.93 reported six
C7519 compiler fence insertions across the whole build.
No such notices in the runner-version build. All full
kernels except the two affected ones match the parent.
Five short-path binaries changed instruction scheduling
or allocation despite the same source algorithm.

An independent CPU graph checked 645120 ordinary returns
and 644952 projection returns. I propagated the latest
known request from every sender and the last use of each
receiving slot in topological order. Removing a dependency
failed three checks. Choosing the previous W phase
instead failed 6096. Both deliberately cyclic examples
were detected. The payload replay covered 64438272
requests, 4027392 tiles, 25 bad controls, and both
ordinary and projection forms of all 128 lengths.
I also checked the complete source ranges, all 16777216
weight bytes, all 33792 activation panels and the 811008
stream settings. See lastread.md for the static and
host results. These tests cannot prove device progress
or timing.

## Credits and unchanged work

The four-row worker builds on our 22bb1e48, 3f595331
and the earlier 84da8b30. I verified the public source
of b3b59f7d against its tree and its benchmark manifest.
The newer 2c64f25c from this account also includes the
two-row release variant in another solver.
The four-row results from ce089314 and f70e021d
motivated the original grid tests. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fixed order of whole clusters follows the prior
measurements in panels.md and placement.md. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 31 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.
