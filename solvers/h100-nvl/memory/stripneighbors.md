# Place both strips of a supplemental pair in the same 2 MiB region

## Hypothesis

I grouped two 256-channel weight strips across
the 32 panels in W1 through W4. In PR 1052,
a supplemental pair visits eight different
2 MiB regions of a 16 MiB plane. Now it
visits one. A regular group on four adjacent
aligned strips visits two. All these counts
are relative to the base of each plane.
They describe address ranges, without
assuming any particular physical page size.

More local transfers could save address
translation or memory request overhead.
My target is 0.1% or about 7 ms per trial.
The total copy volume stays the same and
the narrower spread could also cause more
contention between simultaneous requests.

## Comparison


I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of the first two controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [6dfa9dc2](https://github.com/Layr-Labs/tpow.fast/actions/runs/50982800224) | 1302.843 | 6954.005 | 1411.82 | 367.28 | 0.9200 |
| [6e9f2f4a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50985247328) | 1303.817 | 6948.810 | 1417.09 | 367.42 | 0.6989 |

I verified the ten PR 1052 sources against
their archived hashes and recomputed its
five rates at 1309.123, 1304.340, 1300.011,
1303.817 and 1302.274 TOPS. I kept its 65-grid
batch, six-band overlap, 32-count closing
handoff and its original credit placement.
I dropped the delayed receipt tested in
[PR 1054](creditafterfiveresult.md).

[PR 1018](https://github.com/Layr-Labs/tpow.fast/pull/1018)
used four strips at a time. I previously
tried [one strip](stripweightsresult.md) and
[adjacent K panels](adjacentpairsresult.md).
Here the supplemental order from
[PR 1044](https://github.com/Layr-Labs/tpow.fast/pull/1044)
puts both members of a pair on the same row.
It traverses the pairs in reverse order on
alternate rows, so the two strips used last
on one row are used first on the next.

## Mapping

For strip f in 0 through 15 and panel p
in 0 through 31 the index of the 32 KiB
block is

```
((f / 2 * 32 + p) * 2 + f % 2)
```

The low bit of f moves the origin by 32 KiB.
The remaining three bits select a 2 MiB
region. Multiplying f by 0x108000 and masking
with 0xe08000 places those bits without
overlap. The panel stride is 65536 bytes.
The in-panel swizzle and the 8 KiB slices
used for multicast are unchanged.
Both the packer and all routed and direct
loaders use the same physical placement.

At 65 grids the closing workers take five
additional regular visits apiece. There
are 16645 regular and 16480 supplemental
visits per block. The alternating order
allows the first two W stages to stay in
place across a row boundary. At step one
between columns of the same supplemental
row in L4, the projection has overwritten
8192 bytes of the earlier X panels. The
existing repair replaces just those bytes.
The other 40960 bytes stay in place.

## Checks

I compiled widths two, four and eight and
compared three expressions for the base
of a two-strip group. The primary L34
worker used 3032, 3048 and 3040 instruction
slots on CUDA 13.4.92. I used the first
expression. In the full build this worker
kept 163 registers and went from 3040
to 3032 slots. The primary L12 worker
kept 158 registers and 3744 slots. The
repacker kept 30 registers and grew from
248 to 256 slots.

On CUDA 12.8.93, unrolling just the L12
fallback loop by two removed the control's
32-byte frame and lowered the register
count from 168 to 156. The primary L34
worker stayed at 168 registers. On each
toolkit 35 of 57 bodies matched the
control, and all 57 had zero stack and
local bytes. I checked eight publication
sites and caught 32 instruction mutations
on each compiler. Together the reset and reduction
checks caught 144 changes per build. On CUDA 13 the accumulator
and bias replay caught 264 more mutations.

I independently checked every one of
1048576 aligned vectors and all 2048 slices
of a full plane. The routing replay covered
405504 cases across regular and narrow
groups. Each test caught eight errors.
The supplemental test replayed 2172032
closing block visits and 34752512 stages,
including the projection overwrite and
the next X repair. It caught 16 faults.

I checked 73101 admission cases. The
small-pair replay covered 202752 cases
and caught five errors. The host simulator
covered 1290813 calls, including 391291
online starts and 445484 replays.
It caught four errors. The full-batch
address replay covered 36241920 hidden
tiles, 1159741440 panel reads and all
823680 projections and deferred readbacks.
It caught ten errors. The physical closing
replay covered 2197244 rows and 3374966784
panel reads over all 65 grid counts and
caught eleven errors.

The dependency check treats each publication
as one completed block, weighted by three
on the regular opening path. It detected
27 injected errors at one grid. The clean
graphs drained at one, eight and 65 grids.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1493398608 | 3294336 |
| Closing | 845041600 | 1480505434 | 3207996 |

The arithmetic check interpreted the vector loads
and stores as ordinary copies with the same
addresses and order. The second run exercised
the three output paths of the D4 layout with
shuffled disjoint quads and all eight orientations.
I checked 1048576 channel positions and caught
three corrupted placements. This checks how a
permutation is used. It does not simulate the
GPU auction. I matched 512 digests on both paths,
eight standard cases, six activation prefixes and
three additional Rust digests.

I also repeated the 512-output check with
sixteen explicit partial sums per final dot
product, starting each at 0x2c000. I verified
the accumulated displacement before applying
the corresponding bias correction, including
the wrap in unsigned 32-bit arithmetic.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```
