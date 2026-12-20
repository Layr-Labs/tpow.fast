# Sharing paired weight loads in rectangles and squares

## Goal, 2026-12-19 UTC

Extend [l565](balancesquares.md) to the rectangular clusters
using [the paired global weight layout](adjacentweights.md)
of z536. Use the rectangular 12, 26 and 38 KiB division
described by 50f8aa10, together with the square division of
24, 4 and 28 KiB. Earlier work includes 74450268's 44 KiB
publishers and 9995784c's paired weights. Here a single
assignment per block applies to both shared slots. Every
column participant issues W and all column edges have a
reverse edge on the retained steps. The aim was to bring
the total down to at most 330000 bulk payloads per main
launch with a static loop below 475 slots for ordinary and
570 for projection. An additional 0.1 to 0.3 percent throughput
might be possible if the larger activation slices do not
increase the time waiting for the last arrival.

In 2 by 8 a 12 KiB X sender takes one of four disjoint pieces
in its row. In 4 by 4 the X senders in each row issue 24 KiB
each. In both shapes a rank making this transfer takes the
shorter part of the paired W transfer. The long part is the
rest of 64 KiB on a rectangle or the rest of 32 KiB in each
pair of rows on a square. Thus each sender in a rectangular
group has 38 KiB to read and each in a square has 28 KiB.
Every pair of W pieces is contiguous at source and destination,
even if a rectangular cut falls inside one of the K128 halves.
The row rank determines prefix or suffix. The shape and which
ranks issue X are constant within a cluster across all steps.
All activation, weight, accumulator and result values use
the same physical layout as z536.

Two of seven groups are square on r575. All seven keep
the physical cluster size of sixteen blocks. The X senders
also supply W and wait for nine or seven readers. W-only
senders wait for two or four. Each receiver sends five
or six signals per full stage. Including 112 bias payloads
and counting one return per peer per stage before suppressing
the final partial return in projection, the host totals are

| Main launch | X bytes | W bytes | Payloads | Returns |
|---|---:|---:|---:|---:|
| z536 | 1409286144 | 6584008704 | 430416 | 2064384 |
| l565 | 1811939328 | 5643436032 | 397648 | 1835008 |
| r576, rectangles | 1409286144 | 6584008704 | 315728 | 1261568 |
| r575, two squares | 1811939328 | 5643436032 | 315728 | 1261568 |
| r577, four squares | 2214592512 | 4702863360 | 315728 | 1261568 |

## Screen

r575 through r594 covered both issue orders, two settings
for shuffle of transfer parameters, the three shapes above,
opposite activation colors and cuts from 8 to 32 KiB.
In the 13.4.92 ordinary product, r581 and r583 starting with
weights needed 112 bytes of spills in the screen. r579 had
453 slots on ordinary but 24 spill bytes in projection. An
explicit shuffle on r578 was slightly longer than r575.
Varying only the cut left the loop sizes unchanged. No
hardware evidence for a new cut. Retain the 26 KiB split.

r575 in the 13.4.92 linked build has 468 ordinary and 542
projection loop slots. CUDA 12.8.93 has 484 and 561.
The two full main kernels are the only differences in
the 22 native kernels against z536. Both builds use
163 and 162 registers with zero stack and local memory,
preserve all six full paths' intended commit and wait
sequences and keep opposite input register parity on
all 1824 inspected quantizing IMADs.

## Independent tests

A Broadwell CPU with GCC 13.3.0 ran these development
checks. There was no GPU. The two negative role tests
are expected to exit with an assertion. The build and
test directories are separate from the checkout.

```bash
python3 rgen.py
bash wprobe.sh r575 13
bash headprobe.sh r575 13
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/r575" sm_90a "$v/v12/r575-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/r575-art/build.sh" rf129
python3 kpark.py r575 z536
python3 loop.py -a v1?/r575-art/asm
python3 rcheck.py
for n in r575 r576 r577; do
  g++ -I"$n" -std=c++17 -Wall -Wextra -Werror -O3 rcheck.cpp -o check"$n"
  ./check"$n"
done
bash r575check.sh r575
```

Each of the three assignments passed 9191424 request checks
across the sixteen lengths and all cluster sizes. All 16777216
weight byte offsets were unique. Each shared segment was
compared at 2 KiB granularity including retained contents.
r575 passed the additional checks on all 368640 descriptor
pairs, 92160 masks, 101376 thread roles and 196608 simulated
operations. Dropping one warp and waiting too early failed
the expected assertions. The phase check covered 55085480
dependencies including 1027904 via the reverse chain. The
event graphs covered 4816896 ordinary and 5017600 projection
vertices. All 1260336 and 1259720 required full main phase
orders were present. The two broken graphs were cyclic.
The independent CPU calculation passed eight prescribed
digests, six activation prefixes, three extra Rust comparisons
and all 512 public digests.

**Verdict** Keep r575 for measurement. Reject the weight-first
and spilling options. No throughput, driver, spread, power,
clock, temperature or CPU-usage result available yet.
