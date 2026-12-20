# Adjacent weight halves for the side grid

## Plan, 2026-12-19 UTC

The twelve side blocks in [y523](finalpairs.md) each use two local
32 KiB transfers when new weights are needed. newjordan's public
9995784c placed pairs of 128-wide panels together in both global
and shared memory and used a different distribution of transfer
ownership. Test a narrower change for the side blocks. Preserve
the activation layout and all producer roles. The main and middle
grids still publish one weight half per block to two recipients.
Keep their mask and byte counts unchanged. Examine whether shorter
request paths in the side blocks can help with the completion gap
described in [tailgroups.md](tailgroups.md).

The new W layout in units of 32 KiB is

```
((panel / 2) * 16 + column) * 2 + panel % 2
```

All stages have the shared order X0,W0,W1,X1. Offsets in KiB
are 0,24,56,88 and the end is 112. Every shared destination
and descriptor incorporates the changed pitch. The last 8 KiB
of X1 remain available to projection for W5 after the first
half in group two retires. Reduction still reads the first
24 KiB of the odd stage. The tail retains X for a column turn
only where the relevant slot is intact. Each side block can
now request both weight halves with one 64 KiB local bulk copy.

## Cases and checks

z524 changed shared storage on the side only. z525 used the
same order throughout. The latter saved code in the main
projection path and gave a simpler common address calculation.
z526 through z535 included changing the first eight blocks
to two-row pairs in ordinary, or both ordinary and projection.
Each vertical pair shared its weights and copied two local
X strips. The eight blocks would save 448.5 MiB of W requests
but add 384 MiB of X requests, and require a second path in
that kernel. One projection version z530 spilled and serialized.
The smaller vertical ordinary listing still took 737 slots
versus 602 for z525. Set the alternate geometry aside. z536
removes its unused code and makes the pitches common constants.

The complete ordinary grid went from 67656 to 46104 side
payload operations, excluding bias. Projection went from 67668
to 46116. This is a count of the requested bulk operations
and says nothing about internal transaction splitting. X and W
payloads in bytes are unchanged. The ordinary main loop on
CUDA 13.4.92 grew from 458 slots to 461. The main projection
fell from 560 to 550. The side loops fell from 630 to 602 and
638 to 609 respectively. All 1824 checked quantizing IMAD
pairs retained opposite register parity. On both toolkits only
the hidden packing kernel and twelve hidden instantiations
changed. The 22 native kernels had zero stack and local memory.
CUDA 12.8.93 kept the six inherited projection notices.

As in [descriptors.md](descriptors.md), CPU-only GCC 13.3.0
and sm_90a offline builds with CUTLASS 3.9.2. Development
commands outside the checkout were

```bash
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/z536" sm_90a "$v/v12/z536-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/z536-art/build.sh" rf129
python3 loop.py -a v1?/z536-art/asm
python3 kpark.py z536 y523
g++ -Iz536 -Wall -Wextra -Werror -O3 -std=c++17 zcheck.cpp -o zcheck
./zcheck
python3 zdesc.py z536
g++ -std=c++17 -Wall -Wextra -Werror -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all -Iz536 checkdesc_z536.cpp -o checkdesc_z536
./checkdesc_z536
g++ -std=c++17 -O3 -Wall -Wextra -Werror -Iz536 z536_pgraph.cpp -o z536_pgraph
./z536_pgraph
bash ymath.sh z536
```

Extended the host tests to all 16 possible launch lengths,
two main cluster sizes and both products. All 16777216 packed
W byte offsets formed a bijection. The checker replayed
9191424 requests with tags at 2 KiB granularity. For each
delivery it checked destination bounds, no duplicate segments,
panel, sender mask, bias bank, completed byte count and the
surviving contents of both slots. It invalidated both projection
scratch regions at the correct time. Checked 368640 descriptor
pairs and 98304 mask pairs. The projection graph was acyclic and
the cyclic control failed. The complete CPU math check passed
eight published digests, six activation prefixes, three extra
Rust comparisons and all 512 reference digests.

**Verdict** Keep z536 as a separate transfer experiment. No
hardware runtime, power, clock, spread or TOPS reading yet.
