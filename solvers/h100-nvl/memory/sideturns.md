# Sharing transfers and computing the next side tile

2026-12-19 UTC. The parent of w776 is [u775](sparepage.md).
These tests used GCC 13.3 and CUDA 12.8.93 and 13.4.92
targeting sm_90a on the CPU-only system. No GPU clock, driver,
power, throughput, spread, CPU budget or elapsed device time
was measured.

## Balanced publishers on the integrated worker

Add the [r575 transfer scheme](fixedpublishers.md) to u775,
including the paired W storage, two square groups and fixed
sender splits in the 112 main blocks. Moving X1 also moves
the W5 copy and its descriptors. The W5 prefetch has to
use the logical output column after reassignment. The
short-grid row addresses and truncated last two pairs are
retained. Test replacing zero, two or four of the original
two-row clusters with four-row clusters in the main launch,
two choices of activation publishers and two panel shifts.

The all-rectangular probes w778 and w785 spilled in ordinary
work with 24-byte frames. The other twelve probes agreed in
their main loop counts. Keep w776, which follows the
[earlier choice](mixedgroups.md) of groups zero and two.
The repeated ordinary and projection loops have 461 and
529 slots on CUDA 13.4, both below the targets of 470 and
540. On a full grid the main blocks issue 315728 transfers,
including bias, and exchange 1261568 credits before any
final release suppression. Source requests are 513 MiB
smaller per layer than with the original geometry. There
are 7 and 9 transfers into uniform registers in each
repeated body, respectively, compared with 26 and 26 in
the parent. The launch still delivers all the same bytes
to the destination tiles.

The w776 validation compared 368640 descriptor pairs and
92160 masks. The W5 address test covered 2013696 tile
visits, 2094080 prefetch lines, 193314816 potential issuing
lanes and 126976 descriptors. All matched. The ordinary and
projection event graphs covered 4816896 and 5017600 vertices
and both detected intentionally introduced cycles. The
separate test of 428464160 barrier relationships found no
unproved transitions. A transfer simulator compared 69697536
requests over all 128 lengths and both main launch widths.
All 16777216 packed weight byte positions matched too.

## Current and following side tile

The 12 side blocks get 64 KiB of paired W per load locally.
Each publishes one half of X to its partner. Eight blocks
keep their column. The last four change column three times
and retrace their row addresses on alternating passes.
On a reversal, X can be retained in both slots for an
ordinary layer. For projection the odd slot must reload
because W5 and the reductions have overwritten that region.

In z790 through z825 the transfer index determined the tile,
column and stage. These 36 expressions passed 1769472
stage comparisons, but the shortest projection body grew to
609 slots. Set them aside. In z826 through z861 construct
the current and following tile once each, then select the
following one only at the final transition. The 36 variants
also passed the stage tests. Twenty-five produced spills
and serialization in projection. z862 through z877 tested
compile-time tables for the three distinct row sequences
or all twelve blocks. The 786432 stage comparisons passed,
but half of the projection variants spilled. The shortest
surviving projection had 552 slots, longer than z827 even
before accounting for the table accesses. I did not pursue
warp broadcasts of the tables because the prologue also
needs the initial row in a single elected lane.

z827 uses tile_at for both positions and retains the original
bias request at stage two. Both CUDA versions changed only
the two full side kernels. The main and middle kernels and
all short kernels kept their original machine code. Zero
spills. All 1824 inspected quantization instructions kept
opposite source register parities. The issue, commit and
wait counts remained intact.

| CUDA 13.4.92, side bodies | Ordinary | Projection |
|---|---:|---:|
| u775 | 625 | 618 |
| w776 | 598 | 592 |
| z827 | 484 | 547 |

For z827 the transfer test used the actual side_turn and
side_next helpers in all full side requests. The same
69697536 requests passed. The descriptor, role, dependency
and independent phase checks also passed. Dropping a gate
contribution and returning a slot too early failed as
intended. Both w776 and z827 passed the host calculations
with the actual bias pack and column layouts. Eight standard
digests, six activation prefixes, three extra Rust digests
and all 512 public 16-byte reference results matched.

**Verdict** Keep z827 for integration. It exceeded the
ten percent reduction target on the ordinary loop and fell
short on projection. Both changes may be hidden by tensor
work or introduce new dependencies.

## Scratch commands

```bash
python3 wmerge.py
bash hbprobe.sh w776 13
python3 wcover.py
g++ -Iw776 -std=c++17 -O3 -march=native -Wall -Wextra -Werror wcover.cpp -o wcover
./wcover
bash wcheck.sh w776
python3 wicheck.py w776
g++ -Iw776 -O3 -Wall -Wextra -Werror -std=c++17 -fsanitize=undefined,bounds -fno-sanitize-recover=all wicheck.cpp -o wicheck
./wicheck
python3 zside.py
python3 zturn.py
python3 ztable.py
bash sbprobe.sh z827 13
python3 loop.py -a sideprobe/z{790..877}-13/asm
python3 zcase790.py
python3 zcase826.py
python3 zcase826.py z862.txt
for a in z790 z826 z862
do
    g++ -Iw776 -O2 -Wall -Wextra -Werror -std=c++17 -fsanitize=undefined,bounds -fno-sanitize-recover=all "$a-check.cpp" -o "$a-check"
    "./$a-check"
done
python3 zcover.py
g++ -Iz827 -std=c++17 -O3 -march=native -Wall -Wextra -Werror zcover.cpp -o zcover
./zcover
bash wcheck.sh z827
for a in w776 z827
do
    TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/$a" sm_90a "$v/v12/$a-art/solver"
    CUDA134="$tmp/cuda134" "$v/v13/$a-art/build.sh" rf129
done
python3 kpark.py w776 u775
python3 kpark.py z827 w776
```
