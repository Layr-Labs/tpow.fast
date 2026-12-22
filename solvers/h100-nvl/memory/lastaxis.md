# Use a fixed strip and choose the order of the two weights on the last axis

## Hypothesis

Each primary block reads the same weights
on many successive tiles. Keeping the data
close to the reader could save power over
those repeated transfers. The risks are
higher cost per copy, a larger instruction
stream and extra work during model setup.
An average saving of 50 exposed cycles per
online visit would recover about 3 ms.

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
1303.817 and 1302.274 TOPS. I retained
its six-band overlap, 65-grid layout, 8 KiB
repair, publication counts, scalar output
reductions and CPU path. I reversed the
pause tested in [PR 1089](countedpauseresult.md).

I verified all ten sources and the archive
for AbdelStark's [PR 1087](https://github.com/Layr-Labs/tpow.fast/pull/1087).
Its five rates were 1301.255, 1302.736,
1303.950, 1302.385 and 1301.881 TOPS.
The 1302.385 median at 1409.19 MHz and
367.90 W includes several other changes.
I separated its five-dimensional weight
copy idea and changed how the two operands
are placed and selected.

## Addressing

After repacking, the model no longer needs
the original weights in the scratch buffer.
I store the first two repacked matrices in
the first 32 MiB there, retaining the usual
layer buffers for the CPU, the fallback and
the prefilled paths. Every seed rebuilds
this view inside the timed work.

The map uses byte strides of 128, 16384,
65536 and 262144. One box has dimensions
128 by 32 by 2 by 2 by 2. Each 4 KiB
piece retains the swizzle. The eight pieces
select bits 14, 16 and 18. The strip selects
bits 12, 13, 15 and 17. This leaves bit 19
for the layer choice. Bits 20 through 24
select the panel. Only the last coordinate
varies with the step for a fixed strip.

At initialization the seven main clusters
compare the two orders on dummy weights.
They time the actual 32 KiB local tensor
transfers, alternating the order, ignoring
the first two pairs and counting six votes
per block and 2 MiB region. The chosen bit
combines with the parity of the four strip
bits and the role to select one layer.
Either choice yields a bijection. The
timing affects placement alone.

The main and middle paths multicast the
original 32 KiB panels. Each side issuer
uses two local boxes. I left activation
transfers, the two retained weight steps,
synchronization and all arithmetic intact.

## Checks

I replayed 65536 placement masks, all 28672
setup requests and 132098 ordered timing
comparisons including ties. I packed and
read 201326592 bytes across six orderings,
checking every vector for collisions, bounds
and equality with its logical source. All
16 injected errors were detected.

Both builds have 59 bodies, no stack or spill
bytes, two new kernels and 54 of 57 bodies
unchanged after matching by role. CUDA 13.4.92
uses 158 registers for the 4 by 4 and 4 by 2
opening and 162 for the side. The primary
body grew from 3744 to 3936 slots. CUDA
12.8.93 keeps the twofold unroll of PR 1059.

I checked eight publication sites on both
toolkits and caught 32 mutations per build.
The reset and reduction checks caught 144
per build and the CUDA 13 accumulator and
bias replay caught 264 more.

The physical route check compared the regular
and narrow groups with independent address
formulas in 405504 cases. It caught eight errors.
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

I repeated the 512-output check with the
new packer, eight order masks and the tensor
map read addresses. This replay included
sixteen explicit partial sums per final dot
product, starting each at 0x2c000. I verified
the accumulated displacement before applying
the corresponding bias correction, including
the wrap in unsigned 32-bit arithmetic.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 59 bodies.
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
