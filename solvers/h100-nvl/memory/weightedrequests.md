# Balancing an entire weight visit, 2026-12-20 UTC

## Reason for the split

The full main grid now issues 315616 multicasts per
product, up from [215152](lastread.md).
In [ca4edc28](oneoperandresult.md), a dual-use pair of
weight slots was released after its last read. A weight
publisher sent 32 KiB on each of 14 steps for a total of
448 KiB after the first visit. An X publisher sent 384 KiB.
The measured score was 0.352 percent below the fixed
control 3f595331 and did not justify adoption.
In [l565](balancesquares.md) a limited number of four-row
clusters shared each pair of 32 KiB halves to balance a
single cold request. Revisit that idea on all seven main
clusters, taking the two retained slots into account. Try
to recover 0.3 to 0.7 percent. If the largest individual
request dominates synchronization, balancing a full visit
can still lose to balancing individual stages.

## Geometry

Each column has four weight senders. A pair of adjacent
rows supplies one 32 KiB weight plane. Even row plus
column parity sends X to an entire row as well. If the
share of the dual sender is s bytes and the other share
is 32768 minus s, the steady volumes in bytes are

```
16 * 24576 + 14 * s
14 * (32768 - s)
```

Equality occurs at s about 2340.57. The nearest multiple
of 256 is 2304. This yields 415.5 and 416.5 KiB. At
4096 the volumes are 440 and 392 KiB but each cold
step takes exactly 28 KiB on every rank. The first
visit needs all sixteen weight panels and a bias.

## Ordering

Each rank joins its local 96-thread gate. Its front warp
also waits there before all subsequent issues, so omit
the return to self as in [14967c23](separatecreditsresult.md).
The dual sender needs three external readers in its row
and three in its column. The W-only sender needs the
three others in its column. Every active sender gets the
same count on each step. This differs from the X-only
ranks in b3b59f7d by 0xChqrles and the earlier
independent-slot schedule used by ca4edc28.

A sender P and remote reader Q in the same column have
a reciprocal edge. At retained step t there can be no
fresh weight delivery to Q. However P arms t before
returning t minus one. Q waits for that return before
arming t plus one and arms that step before returning t.
Thus Q has evidence of P advancing its phase before its
next return. All remote X readers have the direct
delivery edge. The final two steps have no following
retention boundary. Bias, projection and final drain
retain the parent's control flow.

## Compiler and CPU experiments

c3414 through c3445 varied the two cuts, including or
omitting the self message, broadcasting the weight
length, transfer order and credit predicate. c3446
through c3477 varied the broadcasts of the address and
publisher predicate and the placement of the PTX copy
conditions. Of these 64 pairs for sm_90a with 13.4.92,
48 had no reported spill or C75 diagnostic. c3451 and
c3467 both gave 449 and 496 slots. c3478 keeps the
2304 cut of c3451 with explicit comments and a size
guard. The first warp sends X before W.

The full CUDA 13.4.92 build gives 449 slots for the
ordinary and 496 for the projection loop against 454
and 494 for the control. CUDA 12.8.93 gives 465 and
517 with six C7519 compiler fence notices across the
solver. The newer build has no such notices. The two
paths use 161 and 168 registers on both compilers.
Each build has 22 complete kernel bodies identical to
the parent. Other hidden instantiations changed in
assembly even though the new protocol is confined to
the two full main products. Both main bodies retain
32 wide signed tensor instructions in their four-step
loop and 128 opposite-parity quantization operations.
There is no stack allocation or local traffic.

A graph covered 5046272 vertices on the ordinary path
and 5246976 on projection. The latest known issue per
rank and slot was propagated through each graph. All
1032192 and 1031688 signals followed the appropriate
wait or initial transfer. The prior collector check
passed 1174992 times per product. The graph caught
two deliberately cyclic schedules and four missing
orders on deletion of a return. Removing the reverse
column links at the second retained step caused 6096
order violations.

The first version of the new CPU checker accidentally
excluded the unchanged peer loop for the middle grid
and detected a byte deficit there. Restoring that loop
fixed the checker. The solver was unchanged. The model
then matched 64438272 requests in 256 layouts, including
4027392 tiles and 2013696 projection positions. It
verified unique delivery in units of 256 bytes on the
two full main grids and detected 25 damaged schedules.
Other tests matched 368640 descriptor pairs and 98304
masks, 811008 settings of the stream replay with ten
negative controls, eight standard digests, six prefixes,
three Rust comparisons and all 512 public outputs.

Both staging host suites passed eight entries and the
second build reproduced all 31 sm_90a kernels. The
machine has GCC 13.3 and CUTLASS 3.9.2 with no local
GPU or driver. Score, peak fraction, clock, spread,
power, temperature and CPU use need an official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

These commands ran in a separate checkout with an
external build directory.
