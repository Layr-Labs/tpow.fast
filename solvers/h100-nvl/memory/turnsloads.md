# Control flow and vector bias loads

2026-12-19 UTC. The parent of both studies is y523 in
[final pairs](finalpairs.md). The throughput and clock figures
of its ancestors do not carry over. These were CPU tests,
compilation and disassembly only. No H100, driver, runtime,
power, spread, CPU usage or TOPS observations here.

## Separating the ends of the K loop

Earlier g7 had used a separate first and last pair of stages
with different operands and spilled heavily. Recheck with the
simpler full grid requests and larger commit groups. Test a
16-stage turn, unrolling 2, 4 or 8 at a time, or handling up
to four on each end separately to remove fixed predicates.
The initial target was eight percent fewer instruction slots
in the two loops combined with zero spills and no extra waits.
For a four-stage body I count all slots from the outer turn's
back edge, plus three extra traversals of the inner body.
This counts both sides of branches, includes instructions for
the elected thread and says nothing about overlap or cycles.

In the 2 by 8 ordinary function the parent counted 2253 slots
on CUDA 13.4.92. All trials separating the first two and last
two stages or more spilled. Examples include q599 with a
24-byte frame and q603 with 56. Explicitly listing the calls
in q623 used 624 bytes of stack, and the compiler serialized
matrix instructions. The two-stage bodies q624 and q625
needed 2637 and 2613 slots. Unrolling eight in q617 used a
96-byte frame. Set all of these aside.

For q627 through q654, keep the body intact and express the
first, last and next requests using the current tile and
stage. Each of the 24 changed address helpers matched all
950272 exact reference requests. q639 and q642 gave 2241
slots for the ordinary layer and 2677 for projection against
2735 in the projected parent. Set these aside too. The
savings fall short of the target.

## Two reversed bias pairs at a time

3eb4de1f, 89ce52a4 and ee9ebef0 discuss four-word bias
loads. Keep the more recent reversal of each adjacent pair
from 84da8b30. In each logical group of sixteen the new order
starts with 1, 0, 9, 8, 3, 2, 11, 10. Only the hidden bias
scatter changes during packing. The shared copy retains its
1024-byte length and its original synchronization. One aligned
16-byte load supplies a thread's two consecutive pairs and
each quantization still uses the original word. The input
layer uses the old 8-byte layout and its own path through
the templated epilogue.

I compared vector and matrix loads, built-in vector reads and
inline assembly, bulk and on-demand loads, and fetching zero
through eight pairs early in steps of two. The matrix version
uses four groups of eight address-supplying lanes with repeated
rows. The tested mapping follows the
[PTX ldmatrix instruction](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#warp-level-matrix-instructions-ldmatrix).
All twenty matrix variants spilled in the full 2 by 8
ordinary probe. h660 initially looked best for that probe,
but in the full builds all three variable-length ordinary
functions spilled. Both CUDA versions showed 16, 16 and 8
bytes of stack. Exclude it despite passing the CPU results.

h695 cleans up h656, which issues each 16-byte vector in
the epilogue and removes the early bias loads. All 22
functions had identical instruction encodings before and
after this cleanup, separately in 12.8.93 and 13.4.92.
No spills. CUDA 12.8 reports its usual six informational
warpgroup arrivals for projection, as for the parent.
All 1824 inspected quantization IMAD pairs used opposite
register parities. The commit and wait positions held.

| Full 2 by 8, CUDA 13.4 | Ordinary y523 | Ordinary h695 | Projection y523 | Projection h695 |
|---|---:|---:|---:|---:|
| Shared loads for bias | 32 | 16 | 32 | 16 |
| Other shared loads | 0 | 0 | 20 | 20 |
| K loop slots | 458 | 452 | 560 | 550 |
| Rest of tile slots | 421 | 408 | 495 | 482 |
| Combined slots for 16 stages | 2253 | 2216 | 2735 | 2682 |

The host test translated the actual repacker and extracted
the pair selections for the three consuming paths. It
checked every lane for sixteen 256-column tiles, including
the address alignment. Removing the reversal or taking
the wrong group of eight each tripped a separate negative
control. h660 and h695 each matched eight standard digests,
six activation prefixes, three extra Rust digests including
the last valid unit with sanitizers, then all 512 independent
reference digests in the optimized test.

**Verdict** Keep h695 for integration. It meets the target
of eight fewer epilogue instructions per tile on both paths.
Removing the early load could expose latency on hardware.

## Commands in the experiment directory

The scratch programs generate one candidate per name, extract
the relevant C++ bodies, and use the same offline toolchains
as the earlier descriptor experiments. The local name rf129 in
the CUDA 13 build script denotes the input source directory.

```bash
python3 qgen.py
python3 qinner.py
bash wprobe.sh q639 13
bash qhead.sh q639 13
python3 qparse.py v13/y523-art/asm single/q{595..654}-13/asm head/q{595..654}-13/asm
python3 qcheck.py
g++ -DAXIS -O3 -Iy523 -std=c++17 -Wall -Wextra -Werror qcheck.cpp -o checkq
./checkq > qchecks.log
python3 hgen.py
bash hbprobe.sh h660 13
python3 hstats.py v13/y523-art/asm single/h{655..694}-13/asm
python3 hclean.py
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/h695" sm_90a "$v/v12/h695-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/h695-art/build.sh" rf129
python3 kpark.py h656 y523
python3 kpark.py h695 h656
python3 hcheck.py
bash hmath.sh h660
bash hmath.sh h695
```
