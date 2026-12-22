# Align the full row length with its stride at 64 grids

## Hypothesis

I reduced the full batch by one grid to
make the actual length of a counter row
match its stride. I also wanted a smaller
working set for the activation and partial
buffers with room for a longer tail. Saving
15 to 30 cycles per visit across both pairs
would be worth about 2 to 4 ms per trial.
More partial work at the end could instead
increase latency.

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
1303.817 and 1302.274 TOPS. I restored its
six-band schedule, original transfers, pair
ordering and 8 KiB repair. The CPU path and
the lead of one grid remain unchanged.

I verified all 438 files in
[PR 1070](eightandrepairresult.md) and
recomputed 1300.084, 1297.713, 1298.127,
1299.864 and 1300.044 TOPS. At 6969.942 ms
its median was 21.131 ms slower than PR 1052.
That was a pitch change at the original batch
size. Here the pitch remains at six shared
bands while the capacity changes.

## Layout

| Quantity | PR 1052 | Here |
|---|---:|---:|
| Full grids | 65 | 64 |
| Units | 823680 | 811008 |
| Activation pages including spare | 66 | 65 |
| Opening visits | 17160 | 16896 |
| Regular row stride in words | 17184 | 16896 |
| Regular closing visits | 16645 | 16389 |
| Supplemental closing visits | 16480 | 16224 |
| Supplemental rows | 2060 | 2028 |

A page holds 792 MiB. The projection buffer
uses 2048 bytes per unit, saving another
24.75 MiB. During a full batch the last
activation region ends at byte 53150220288
exclusive and the last partial ends at byte
1660944384 exclusive. Both offsets use
wide arithmetic. Five visits still move to
the regular path. These visits cover rows
65536 through 65555. The supplemental
path takes rows 65556 through 67583.

The active row now has 528 complete groups
of 32 words. Two admission words still
precede the regular counter area. Its base
is eight bytes past a 128-byte boundary.
The change removes the unused 24 words
at each row end without shifting that base
within a line.

## Checks

I verified the nine changed CUDA 13 kernels
against PR 1052. All 57 had the same register
counts and instruction lengths. The only
changes in the disassembly were 13 admission
offsets from 0x86500 to 0x84400 and 13 row
strides from 0x4320 to 0x4200.
I checked the raw bytes of each unchanged
instruction and detected all 26 changes
back to the original offsets.

I retained the twofold unroll of PR 1059
for the general opening loop on CUDA 12.
There were 48 identical bodies on each
toolkit and zero stack or local bytes.
The eight publication sites passed on
both builds. Per build the publication
test caught 32 changes and the reset and
reduction checks caught 144. The CUDA 13
accumulator and bias replay caught 264 more.

I extracted the counter bases and index
functions, checked 13312512 positions
across the online, prefill and closing
layouts, and caught all ten mutations.
The admission test covered 73101 cases.
I verified the host planner across 1290813
calls including 391282 online starts and
446070 replays. All four defects were
detected. The full-batch address test
covered 35143680 hidden tiles, 1124597760
panel reads, and 811008 projections and
deferred readbacks. It caught ten faults.

Across all 64 grid counts I checked
2130664 regular closing rows and
3272699904 panel reads. The test detected
eleven errors. The supplemental replay
covered 2106112 closing visits and
33697792 stages. It caught 16 changes.
The physical routing and narrow-pair
tests covered 405504 and 202752 cases and
caught eight and five errors respectively.

The dependency graphs model a publication
as one completed block, weighted by three
on the regular opening path. They detected
27 injected errors at one grid. The clean
graphs drained at one, eight and 64 grids.

| Pair at 64 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 859803648 | 1470423216 | 3243648 |
| Closing | 832044864 | 1457729434 | 3158652 |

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
