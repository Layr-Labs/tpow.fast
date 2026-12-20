# Compact weight visits on four rows, 2026-12-20 UTC

## Hypothesis and sources

The [timed layout](timedlayoutresult.md) fell short of
the earlier two-row worker on H100 NVL at 400 W. Return
to the fixed 0124563 assignment and aligned reduction
phases from [panels.md](panels.md). In d6ffb54d, 0xChqrles
showed a 768-row activation band could keep throughput close
to ce089314. The earlier [paired weight experiment](adjacentweights.md)
tested two 32 KiB panels in sequence on a two-row grid
after reading the description by newjordan in 9995784c.
Here use that packing with four senders. This should let
each main group request one contiguous 192 KiB region of X
and one contiguous 256 KiB region of W per cold stage.
It should also shorten the issue sequence of each side
pair. The 12 side blocks can be late even while the
seven main groups stay close to the ideal tensor cycles.

## Address mapping

g2375 uses four rows per activation band. In units of
24 KiB address the tile with row r and panel p by

```
((r / 4) * 32 + p) * 4 + r % 4
```

All integer divisions here round down. The main requests
in a strip start 64 panels later per iteration. The last
short call retains its full page allocation. For a 256-wide
output column c, in units of 32 KiB the W panel is at

```
(p / 2) * 32 + 2 * c + p % 2
```

The existing SW32 byte map stays inside each W panel.
For the four main rows with their column fixed, each block
multicasts the corresponding quarter of the 64 KiB region.
For the main columns on a fixed row, each block delivers
one 12 KiB quarter of X. The middle group has two 24 KiB
X sends. On the side, each sender multicasts one 24 KiB
piece of X and copies the full 64 KiB of W locally.
The adjacent W slabs occupy shared offsets 24 to 88 KiB,
between the two X slabs. Every copy and descriptor uses
this order. The projection still consumes the high half
first and stores its weight slice in the final 8 KiB of
the second slot. Its reductions use the first 24 KiB.
No bias, payload size or credit count changed.

The side requests excluding bias fall from 67,656 to
46,104 for an ordinary product and from 67,668 to
46,116 for projection. This is a count of bulk operations.
For the side in an ordinary pass X still reads 603,389,952
bytes and W reads 1,412,431,872. The number of internal
transactions and the resulting power are unknown.

## Compiler comparisons

Compiled 32 paired variants with CUDA 13.4.92, sm_90a.
The initial 16 compared a 768 or 384 row height,
explicit or combined broadcasts of masks, the new
common shared order versus changing only the side, and
two orders of the four W senders. Eight more compared
192 and 1536 row heights. The last eight used the
second band's original 16-panel phase. All 32 compiled
without spills or a matrix serialization warning. For
the smaller and largest heights the best ordinary and
projection loops matched g2375 at 454 and 494 slots.
Keep the 768 height as it makes each region contiguous
within one group. There is no measured hardware ranking
among these variants.

| CUDA 13.4.92 full loop | 22bb1e48 ordinary | g2375 ordinary | 22bb1e48 projection | g2375 projection |
|---|---:|---:|---:|---:|
| 4 by 4 | 465 | 454 | 507 | 494 |
| 4 by 2 | 470 | 454 | 506 | 500 |
| 1 by 2 | 615 | 574 | 611 | 590 |

The counts are static listing lengths, including branch
targets. Every row still has 32 main matrix instructions.
Both CUDA versions emitted eight further 64 by 32 by 32
matrix instructions in each of the six projection paths.
The compile log has unused descriptor diagnostics in
the pass without SM90a operations. CUDA 12.8.93 inserted
six C7519 arrivals. CUDA 13.4.92 had none. The 31 kernels
in both builds used no stack or local memory.

## Checks

All 16,777,216 weight offsets are distinct and matched
a separate expression for the panel and swizzle. The
33,792 X panels and 229,376 main sender addresses in
14,336 groups matched the predicted ranges, including
addresses omitted by reuse. The first range test compared
sorted pairs to the unsorted index. Correcting the test
to require duplicates of 0, 1 and 2, then one 3 in each
sorted set of seven, passed. All 368,640 descriptor pairs
and 98,304 multicast masks matched. The placement checker
inspected 2,178,048 outputs in 256 combinations of length
and group size. The request replay inspected 64,438,272
stages with both epilogues and caught 15 injected faults.
A dependency graph check detected all four cyclic controls.
An independent stream test covered 811,008 cases with
ten detected faults. The CPU dense replay passed eight
small digests, six activation prefixes, three independent
Rust comparisons and all 512 public outputs. These checks
cannot validate GPU progress, time or power.

```bash
python3 ggen.py
for a in g{2375..2390} g{2391..2406..2} g{2407..2414}; do bash fprobe.sh "$a" 13; done
python3 a4compact.py single/g2*-13
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/g2375" sm_90a "$v/v12/g2375-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/g2375-art/build.sh" rf129
python3 loop.py -a v13/f2373-art/asm v13/g2375-art/asm v12/g2375-art/asm
python3 gverify.py g2375
bash gcheck.sh g2375
python3 gdesc.py g2375
g++ -std=c++17 -Wall -Wextra -Werror -Ig2375 -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all checkdesc_g2375.cpp -o checkdesc_g2375
./checkdesc_g2375
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all -Ig2375 granges.cpp -o granges
./granges
g++ -Ig2375 -DFJOINT -std=c++17 -march=native -O3 -fsanitize=undefined,bounds -fno-sanitize-recover=all fgraph.cpp -o g2375graph
./g2375graph
./g2375stream
bash gmath.sh g2375
```

The local GCC 13.3 machine had no driver or GPU. Keep this
as a separate ranked experiment with the earlier source
unchanged pending its official result.
