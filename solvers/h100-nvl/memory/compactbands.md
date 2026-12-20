# Two adjacent weight panels in a four-row cluster

## Motivation

Our earlier 22bb1e48 scored 1254.704 TOPS with clean
conformance and audits. Its timing search added 94
dense products at initialization and did not give a
measured benefit. The fastest recent four-row results
include ce089314 and d6ffb54d at 1263.785 and 1262.912
by 0xChqrles and f70e021d at 1263.479 by AbdelStark.
The 768-row activation band in d6ffb54d covers the
whole height of a main cluster. The earlier global
packing study in adjacentweights.md, informed by
9995784c by newjordan, aimed to keep the two halves
of a weight visit together. Test both on the stationary
four-row schedule with aligned reduction phases and
the fixed group assignment 0124563 from panels.md.
Use the normal short warmup and omit the extra layout
timings. Preserve the CPU suffix and both channel orders.

## Transfer layout

A full four by four cluster uses contiguous input
regions of 192 KiB for X and 256 KiB for W on a cold
step. Each sender multicasts one 12 KiB X piece and
one 16 KiB W piece. The middle group has two senders
per input row. Each side block receives the other
X panel from its partner and can read both W panels
in a single 64 KiB bulk operation. The two W slabs
are adjacent between the two X slabs in shared
memory. The projection still borrows 8 KiB at the
end of the second X slab and uses the first 24 KiB
for reduction. The next tile can retain both W
panels in each of two stages.

Side bulk requests excluding bias drop from 67,656
to 46,104 on an ordinary product. A projection needs
46,116. Requested byte totals are unchanged. The
ordinary main loop shrinks from 465 to 454 static
instruction slots with CUDA 13.4.92, and the main
projection from 507 to 494. See compactvisits.md for
the middle and side paths and the 32 compiler variants.

## Checking the mapping

For a tile row r and 128-wide panel p the X address
in 24 KiB units is ((r / 4) * 32 + p) * 4 + r % 4.
A 256-channel column c uses a W offset in 32 KiB units
of ((p / 2) * 32 + c * 2 + p % 2). The intra-panel
order of weight bytes still uses 32-byte planes with
the same swizzle. The four ranks within one output
column use the four successive 16 KiB regions. Check
the combined address of the precomputed base and each
increment against this formula. For each of the 16
reduction steps on all 128 visits the four clusters
on the first band share one 192 KiB input region.
The other three share a second one. Sort the seven W
bases and require pairs for groups 0 through 2 and
one occurrence of group 3. The first independent
range checker mistakenly compared sorted and unsorted
indices. I corrected that check before accepting the
result.

Both X panels still retire before the first block can
reuse their storage. The upper X panel can serve the
projection after its last multiply retires. The weight
quarters occupy offsets 24 to 88 KiB. No new credit is
needed for a change of destination pitch. A change to
32 KiB weight-layout offsets in the transfer replay
makes it fail, as does shifting the start of an X tile.
I also confirmed eight projection instructions on the
accelerated architecture in every projection kernel
in both builds. A compiler pass with SM90a operations
disabled warned that its descriptor variables were
unused.

## Credits and unchanged work

The four-row shape and middle and side split follow the
public comparisons above, cdd72e2a, 7893d8de and f88881c6.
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

## Validation

The layout checks verified every weight byte, 33,792
activation panels, 14,336 contiguous ranges of each
operand and 368,640 descriptor pairs. A transfer
replay covered 64,438,272 stages including the short
cases and detected 15 deliberately injected faults.
The dependency graph caught four cycles and the
811,008-case stream test caught ten further errors.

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
