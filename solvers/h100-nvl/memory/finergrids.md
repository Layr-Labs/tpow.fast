# Projection and partial grids

2026-12-19 UTC. Further work on [h695](turnsloads.md). All
numbers here are static or from CPU checks. No GPU runtime,
clock, power, CPU limit measurement, driver, spread, or TOPS
observations for these two experiments.

## Weight prefetch, descriptors and projection stores

The approach in 7ae45766 by 0xChqrles and f0d8d519 by ercw
simplifies three calculations for W5. With our previous
changes to commits, conversion and barriers, the test was
whether at least three percent of static slots could be
removed from a projection tile without spills or extra waits.

A main or middle block keeps the same 256 columns. Use the
64 lines of its 8 KiB W5 slice as a prefetch target once
at entry. Issue this hint in the smaller side grid at the
start of any iteration that needs a fresh bias. The actual
copy and all waits remain at the old positions. Use the low
32 bits of the descriptor as a base plus a compile-time
offset in 16-byte units. The common high word never changes.
The elected issuer of each partial reduction is in the first
warp of a four-warp group. Pass that warp index explicitly
for both ends of the bulk operation. Each thread still stores
to its own warp's part of the slab.

i696 through i722 probed the prefetch, a low word with or
without a broadcast and different expressions for the
issuer. i708 changed the prefetch and the low word. In
i709 the equivalent formulation of the destination as
(3 times the tile row plus group ID) times 2048 words
caused a 16-byte spill frame and C7519 serialization.
For i741 through i772 the source and destination expressions
varied independently. Using 12 times the tile row plus
four times the group ID, in 512-word units, avoided that
penalty. Keep the existing per-store cache policy. The
alternative shared policy saved six static slots in i765,
but would extend the live state across the turn.

| CUDA 13.4.92, 2 by 8 projection | K loop | Rest of tile | All 16 stages | R2UR in function |
|---|---:|---:|---:|---:|
| h695 | 550 | 482 | 2682 | 33 |
| i708 | 524 | 464 | 2560 | 34 |
| i773 | 524 | 460 | 2556 | 32 |

The slot count includes all branch arms. i773 changes only six
projection functions among 22 in both 13.4.92 and 12.8.93.
No stacks or spills. The full 2 by 8 kernel kept 157
registers, six commit points in the repeated body and seven
waits before the last projection. The C++ test extracted
the descriptor, issue and prefetch expressions. It compared
126976 possible low addresses and offsets, 254976 prefetch
lines and 24109056 possible elected lanes across 251136 tiles.
The full host calculation matched the independent digests.

**Verdict** Keep i773 for integration. It saved 4.70 percent
of the projection loop slots. Actual load latency and speed
still need hardware evaluation.

## Short grids at single-step granularity

The new pending entry 8dbeb250 by 0xChqrles reported
unnecessary work at the end of partial grids. At 792 units
per quantum, moving the CPU suffix boundary by a few units
could change the GPU work by eight steps. Test reducing this
to one step without any change to the full kernels.

In t774 the first 128 blocks compute eight rows of tiles per
step. The other four blocks together finish one more row
per group of four steps. Each such row holds twelve units.
Take as many whole 396-unit groups as possible, then allow up
to four steps of 96 units each for the remainder. For the last
four blocks, round the number of iterations down to a multiple
of four. The row base must use the original unrounded count.
When fewer than four steps are requested, the last two pairs
execute no tiles and participate in cluster setup and exit.
Round the embedding allocation in use up to 128 rows and clear
the full physical accumulation range, including all padded
tiles. The emitted vector count remains the requested count.

The original 128-step bodies kept identical machine code.
Exactly two short-grid side kernels changed in the two CUDA
builds. All 22 functions have zero stack and no spills. The
host tests covered all 101376 bundle lengths with 456192 grids
and 40233312 digest blocks. Across those lengths, summed extra
units fell from 40094208 to 4981248, and worst-case extra
units fell from 791 to 107. At 512 units the old grid used
eight steps and the new one uses six. At 4194304 units with
a hypothetical 3036-unit suffix, the last grid would use 97
instead of 104 steps. At 3040 both paths use 96.

For all 128 step counts and the main cluster width fallback,
the expanded transfer simulation matched 69697536 requests,
including retained X and W, payload size, peer masks, bias
banks and every weight byte. A separate proof check covered
430067832 empty barrier relationships, all ordered by direct
arrival or by the reverse credit chain. Removing the cap on
the remainder, under-padding the embedding or truncating the
row base all caused expected failures in independent controls.

**Verdict** Keep the finer granularity. This removes redundant
work, but it affects just the last partial grid.

## Reproduction in scratch

```bash
python3 igen.py
bash qhead.sh i708 13
python3 imove.py
bash qhead.sh i757 13
python3 iclean.py
python3 tnew.py
for a in i773 t774
do
    TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/$a" sm_90a "$v/v12/$a-art/solver"
    CUDA134="$tmp/cuda134" "$v/v13/$a-art/build.sh" rf129
    bash hmath.sh "$a"
done
python3 irep.py v13/{h695,i708,i773}-art/asm
python3 kpark.py i773 h695
python3 kpark.py t774 i773
python3 icheck.py i773
g++ -Ii773 -O3 -Wall -Wextra -Werror -std=c++17 -fsanitize=undefined,bounds -fno-sanitize-recover=all icheck.cpp -o icheck
./icheck
python3 tcover.py
g++ -It774 -std=c++17 -O3 -Wall -Wextra -Werror tcover.cpp -o tcover
./tcover
python3 tphase.py
g++ -It774 -std=c++17 -Wall -Wextra -Werror -O3 tphase.cpp -o tphase
./tphase
python3 tlast.py t774
g++ -It774 -O2 -Wall -Wextra -Werror -std=c++17 -fsanitize=undefined,bounds -fno-sanitize-recover=all tlast.cpp -o tlast
./tlast
python3 tneg.py
```

As in [the bias study](turnsloads.md), hmath checked each
variant against eight prescribed outputs, six activation
prefixes and three additional Rust digests with sanitizers,
then all 512 independent 16-byte digests with optimization.
The label rf129 is local to each CUDA 13 build directory.
