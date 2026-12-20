# A 2304 byte weight share for activation publishers

## Objective

Our earlier ca4edc28 separated all activation and weight
publishers and kept a weight slot live over each tile
boundary. It scored 1252.872 TOPS against the preceding
3f595331 at 1257.295. Fewer requests alone did not give
a clear benefit. This revision balances the amount of data
per sender over a full visit. It also makes all weight
edges reciprocal. The baseline is the single issuing loop
of 3f595331. The separate readers of 450de140 gave
1257.190 TOPS. Keep the simpler original loop.

The smaller peer sets in b3b59f7d by 0xChqrles and our
own l565 experiment motivated the new version. The latter
balanced individual cold stages only on a subset of the
grid. This time every square cluster uses a different
split taking account of retained slots, with all four
ranks active in a column and half active in each row.
The risk is that differences in the time to finish one
stage matter more than the totals across a visit.

## Geometry

Each square cluster still covers four 192-row strips
and four 256-column weight tiles with the same 16 ranks.
Let r be the rank modulo four and c be the rank divided
by four. Even r plus c marks a dual sender. Each of the
four rows has exactly two. Each supplies a whole 24 KiB
activation strip to all four blocks of that row. The
first comes from the dual sender with c below two,
the second from the one with c at least two.

Every rank supplies a part of one 32 KiB weight panel.
Rows zero and one jointly supply the low panel, rows two
and three jointly supply the high one. In each pair the
even row supplies a prefix and the odd row the complement
starting at the same offset in global and shared storage.
There is exactly one dual sender in each pair. The two
parts are 2304 and 30464 bytes, the former belonging to
the dual sender. This preserves the paired weight layout,
alignment and the 112 KiB destination of a cold stage.
No instruction consumes a partial result. The ready
barrier still expects the original total for each step.

Apart from the first visit there are 16 activation reads
and 14 fresh weight requests on each dual sender, and
14 weight requests on the other sender. This yields
425472 and 426496 bytes. At a 4096 byte cut, which
equalizes individual cold phases at 28 KiB, the total
would be 450560 versus 401408 bytes. The cut is the
nearest 256-byte multiple to equality across the full
visit. The first visit is an exception that requires
both initial panels and the bias, just as in 3f595331.

## Returning each slot

A dual sender waits for three other readers in its row
and three in its column. A weight-only sender waits for
three in its column. The local reader joins the 96-thread
gate with the other local groups. Its first warp is also
the collector and performs all future issues in sequence.
There is no self message. Each block sends to every other
member of its column and the external dual publishers in
its row. These sets stay fixed for the entire grid.

The empty barrier advances on both retained steps even
when a rank has no payload to send. On fresh steps a
publication proves the sender passed its previous wait.
At a retained step t there is no such weight publication.
The column edges instead supply a reverse chain. Sender
P has to arm t before returning t minus one to reader Q.
Q needs the latter before issuing t plus one. It arms t
plus one before returning t back to P. This includes the
boundary where the preceding projection return uses the
deferred reader contributions. All new activation reads
have a direct edge. This ordering is specific to the
placement of the issuer in the existing loop.

The main ordinary product now sends 1032192 returns
and the main projection sends 1031688. The corresponding
original values were 1605632 and 1604848. The new
multicast count is 315616 plus 112 initial bias copies.
The full main grid still requests 2818572288 X bytes
and 3292004352 W bytes. The middle, side and short grids
keep their original operation and consumer geometry.

## Testing

I screened 64 pairs with CUDA 13.4.92, including two
cuts, different placement of the predicates, reversing
the copy order, broadcast choices, two mask constructions
and the earlier self return. The selected full square
loops span 449 and 496 instruction slots on that compiler.
CUDA 12.8.93 gives 465 and 517. These counts include
branches. Register use is 161 and 168 respectively.
There were six C7519 compiler fence notices in the
older compiler across the whole solver and none in
13.4.92. All main quantizer inputs have opposite parity
in the checked instruction pairs. In each toolchain
22 of the 31 kernel bodies matched the baseline. This
includes all the kernels outside the hidden group.
Other hidden instantiations have some assembly changes
even where the new branch is inactive.

The transfer checker compared all 64438272 requests in
the layout sweep. Every 256-byte section of both weight
and activation panels in the changed main kernels was
checked for exact receipt. The full graph test covered
all phase orders and over a million previous collector
checks per product. Removing the reverse links produced
6096 violations. A separate set of 25 bad transfers
and ten mutated dispatches were detected. See
weightedrequests.md for the tests and a corrected
omission in the checker on the unchanged middle launch.

## Credits and unchanged work

The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The 24 KiB X payload was also used in ca4edc28.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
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
