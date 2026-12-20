# Two-block clusters with one partner notification, 2026-12-20 UTC

## Reason to test

The 4fd7dbff [alternating grid](swappingrolesresult.md)
at 1252.877 TOPS nearly tied the old static checkerboard.
Its saving in multicast count was insufficient. Start from
f135229d at 1261.065. The [older tail study](tailgroups.md)
on a 310 W NVL found about 131 extra cycles per visit on
the slowest four blocks in an ordinary product. A change
that affected only those four blocks could therefore
move the join time of the three grids. Try to recover
0.1 to 0.4 percent overall by specializing the side transfers
and the handshake at the end of each step. This does
not assume that the same bottleneck dominates this worker.

The [adjacent panels](adjacentweights.md) allow a local
64 KiB weight request on the side. The [issue order
study](issuedelay.md) found little standalone benefit from
moving a request across the current ready check, but no
clear timing downside either. Include both orders in
this comparison. Keep the 112 main and eight middle
blocks of the alternating pairs control. Keep the
35-way assignment search on warm activations. Leave all
partial-grid and input logic alone.

## Twelve blocks in six clusters

A complete invocation of the side grid performs 128
visits per block and 16 steps per visit. Each visit
is a dense product for 192 rows and 256 columns with
4096 terms. Denote the side block by b from zero to
eleven. A pair has the same row and complementary
activation halves. The first eight blocks cover
columns 14 and 15 on rows 8i + 4 through 8i + 7
of tiles at visit i. The last four cover rows 1024
through 1055, once for each of four column groups.
They walk forward in every group. The previous loop
reversed on alternate groups to retain up to two
X stages. In this experiment both halves of X are
fresh each step. There is a direct dependency from
each producer to its partner on every step, including
the turns. All 32 supplemental rows are disjoint
from the first 1024.

Let g be the step from 0 to 2047, i be g divided by
16, b mod 2 the half. The first eight blocks have
one 2048-step interval. The last four have four
512-step intervals. On step zero of each interval
fetch the bias into the bank corresponding to the
interval parity. On the first visit of an interval
fetch weights for all sixteen steps. On other
visits retain both weight panels of each of the
last two steps. The new first pair of steps uses
them in the same slot order because the step index
is XOR 14 on odd visits. Fresh W uses one aligned
64 KiB request. The X multicast sends 24 KiB to
both members. The ready count is in bytes including
the optional 1024-byte bias and local weights.

The activation band contains four rows of tiles
and 32 panels. Precompute the initial row address
and include the half index from the start. In
units of 24 KiB add four times the first panel
index and a visit term. In the first eight blocks
the latter is 256i. In the last four it is the low
two bits of i plus 128 times bits two through four.
Both expressions use the same outer multiply. The
full-turn byte counts per grid are 603979776 for X,
1412431872 for W and 24576 for bias. There are
24576 X and 21552 W requests. This adds 24 X requests
in an ordinary side grid or 12 in projection, 576
and 288 KiB respectively, with the same number
of W and bias transfers.

## Ordering

After both halves are ready the front warp issues
the next request, except at the last step. Before
overwriting a slot it has passed the local gate
for that slot and waits for one partner on the
empty barrier. The front warp participates in
the gate with the first warp of each of the other
two groups, 96 threads overall. Only its elected
lane notifies the other block. The sender therefore
cannot issue a second time before consuming the
partner's previous notification. Conversely, for
a partner to return a slot the new activation must
have arrived, so the sender must have completed
its preceding wait. The parity of that wait is
one XOR the low bit of g shifted right by one.
Both partners send on every step. The notification
on the final odd step is omitted for projection
as in the parent. There is no following wait in
that case. The asynchronous projection reductions
continue to use their existing deferred releases.

Bias loads during transitions use a different
bank from the one read by the preceding epilogue.
There are 32 visits between switches. The earlier
visit that used this bank finished long before
the overwrite, since all its readers must make
the intervening local gates. The final physical
X half holding W5 is written only after that
part of the operand has been consumed. Both
projection readers with a deferred release and
the local reader in group zero are modeled.

## Compilation and independent tests

For the initial 56 cases I varied the address
expression, bias step, broadcast, elected or fixed
notification lane, direction on the last four and
issue order. The first generator accidentally
replaced a substring of kXStep. It failed to compile.
I fixed the generator and rebuilt the set. Another
52 cases factored the activation base and moved
parts of the visit calculation out of the issue
path. I rejected c4465 and c4476 for serialization
or spills in the CUDA 13.4.92 listings. The
other 106 pairs met the checks. The best two
differed in how they expressed panel rotation.
I also compiled six pairs with CUDA 12.8.93. Keep
the masked panel calculation in c4504 and gate
the new broadcasts at compile time in c4523.

The ordinary and projection loop lengths on 13
went from 574 and 590 to 480 and 547 instructions
including producer paths. R2UR counts went from
40 and 46 to 14 and 14. The new counts on 12
were 496 and 568. Both versions use 158 and 154
registers. There were no spills or local stacks.
CUDA 12 retains the C7519 diagnostics. The 13
listing keeps six and seven DEPBAR in the loops
and 32 main tensor operations in each. For each
compiler 32 of 34 kernel bodies were identical to
the parent. In both sets I checked the opposite
register parity of all 1536 multiply and add pairs
across the twelve dense product kernels.

The exact address expressions from all 108 cases
passed 2654208 step checks, covering 4984416
requests with bias. The final cleaned code also
passed separately with 14 negative controls.
The independent test of the actual leader and
notification expressions checked 294912 lane
predicates. Two orders of rank execution covered
98304 sends, 98208 waits and 98280 notifications.
All six faulty cases failed as intended.

For each of ordinary and projection I constructed
six dependency graphs with two blocks each and
2048 steps. The ordinary totals were 540696
vertices and 800220 edges. With 4608 projection
readers the totals were 562200 and 836976. Each
case checked 49104 reuse relations and 24552
remote waits. Four deliberate cycles, a missing
return and a missing crossover were rejected.
Moving the leader to group one introduced a
cycle in this model. I treated that as a cycle
test after it failed earlier than the expected
reuse check. The model tests intended ordering
and cannot establish device progress.

The full-grid and partial-grid replay covered
8960 layouts, 76231680 positions and 64438272
requests, with 25 negative controls. Independent
checks covered 368640 descriptor pairs and 98304
masks, 2621440 projection bytes, 35 choices
of cluster placement, 210 timing cases and
2566 injected call failures. The tests include
1703116800 activation vector accesses in the
placement model. The mocked host launches covered
811008 schedules, 2433024 bundles and 55148544
grid launches, including 405508 graph paths.
The staged build matched all 34 bodies on 12.8.93.
Both host suites passed eight cases. The separate
CPU replay matched 512 public outputs, eight smaller
cases, six prefixes and three Rust comparisons.

Local tests used GCC 13.3, CUDA 12.8.93 and 13.4.92
targeting sm_90a and CUTLASS 3.9.2. The scratch
driver scripts are outside the submitted solver.
There is no GPU or driver on this machine. Actual
throughput, spread, clock, power, temperature and
CPU samples require a ranked run.

```bash
python3 c44gen.py
python3 c44more.py
for v in c{4415..4522}; do bash sbprobe.sh "$v" 13; done
for v in c4488 c4494 c4480 c4424 c4504 c4510; do bash sbprobe.sh "$v" 12; done
python3 c44tally.py 13 c44cases c44morecases
python3 c44tally.py 12 c44cases c44morecases
bash c44wire.sh c{4415..4522}
python3 c44clean.py
for x in c44check c44graph c44wire c44phase xdesc w35test xsel41 b41wrap gmath; do bash "$x.sh" c4523; done
python3 l38parity.py c4523
```
