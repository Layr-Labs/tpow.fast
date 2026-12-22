# Split the 16 projection writers between two instruction orders

## Hypothesis

In the final projection each block adds sixteen
results per lane. Sixteen blocks contribute to the
same words. I want fewer blocks requesting the same
128 bytes at the same time. I kept one common base,
an immediate offset on each addition and the original
projection weight layout. I changed the order of the
additions on half the regular blocks.

With 87000 visits per worker and a 1.3 GHz effective
clock, saving 130 exposed cycles on every visit would
buy about 8.7 ms. PR 982 needs about 8.6 ms overall.
This estimate is a target. The stores are asynchronous,
and the time to select an order could outweigh any
reduction in queuing.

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
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |

Dadon’s [PR 1021](https://github.com/Layr-Labs/tpow.fast/pull/1021)
combined eight ordering patterns with other changes
and scored 1300.884 TOPS. My [PR 1030](https://github.com/Layr-Labs/tpow.fast/pull/1030)
used four groups of projection columns at 1298.963.
[PR 1031](https://github.com/Layr-Labs/tpow.fast/pull/1031)
used eight groups at 1296.084 with several other edits.
The column approach in my PR 1030 needed four
addresses and a new split of the accumulator resets.
Here I left the 32 early writes in place. There
is no column rearrangement or assumption about
alignment of the base pointer.

## Mapping

I use bit one of the block index. It is constant
across a block and it splits every logical row
of every 4 by 4 cluster evenly. The physical
ranks from the existing row function are

| Row | Bit clear | Bit set |
|---|---|---|
| 0 | 0, 12 | 6, 10 |
| 1 | 1, 13 | 7, 11 |
| 2 | 4, 8 | 2, 14 |
| 3 | 5, 9 | 3, 15 |

The four regular L4 clusters supply sixteen strips
per row. On CUDA 13 the eight blocks with the bit
clear use indices 8 through 15 followed by 0 through
7. The other eight use 0 through 15. With synchronized
starts the two groups are always 1024 bytes apart.
Physical arrival times can differ. The auxiliary
and sequential workers use the original order.

In both branches register j adds to the word at
512 times the unit plus the lane plus 32 times j.
The unit is twelve times the tile row plus the warp.
There are 32 lanes and sixteen values, so this covers
exactly 512 words once per strip per unit. The
first sixteen reset destinations are visited in
the same order as the corresponding outputs. The
next eighty follow the iteration number. The last
32 have their own window before the reductions.
The accumulator offset and every product are unchanged.

## Compiled paths

I tried two and four orders and two ways of timing
the resets. The four-order body had 3608 slots and
a series of comparisons after the wait. I picked
two orders with a single uniform choice because
the compiler could compute the predicate before
the last matrix operation finished and allocate
R24 through R39 to the output. These are also the
first sixteen accumulators in the following visit.

The CUDA 13.4.92 main closing body has 3368 slots
and 168 registers versus 3256 and 166 for PR 982.
There are 32 static reductions and sixteen executed
per path, with a single base and offsets of 128
times the output index. All other 56 bodies are
byte-identical. All 57 CUDA 12.8.93 kernels match
my PR 1015 with its fallback masks. Neither compiler
used a stack or spilled.

## Verification

I traced the branch in the full disassembly from
the block index through the uniform mask and the
predicate copy. I followed both targets to the join
and checked all sixteen offsets, their matching
source registers and the 128 accumulator writes.
I rejected 261 individual omissions, including
the two branch instructions. The single CUDA 12
path caught all 144 omissions. The separate CUDA 13
trace from bias loads through the projection inputs
caught 264 faults. The four publication sites in
each build caught sixteen damaged cases per build.

I extracted the new routine and the original lane
calculation into a host test and replaced the GPU
adds with indexed additions. I shuffled the order
of blocks, changed the starting buffer offset and
compared the final words with a reference using
ascending indices. The test covered 15728640 adds,
94371840 late resets, 983040 summed output words and
40960 histogram bins. I checked the address bases
for 31858176 threads over the regular interval of
an 81-grid batch and detected all nine mutations.
This check used bounds and undefined behavior
sanitizers.

The generated host, address, strip and graph tests
are byte-identical to the controls used for PR 1023.
The strip replay matched 3402324 rows,
54447552 publications, 54437184 receipts
and 5225969664 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 81 grids.

| Pair at 81 grids | Slots | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

The independent small pair
model covered 202752 cases and detected five
errors. I checked 73101 admission cases.

The host simulator covered 1290813 calls, including
391911 online starts and 445630 replays. The
address replay checked 56111616 hidden tiles,
1795571712 panel reads and all 1026432 projections
and deferred readbacks in a full batch. The two
tests caught four and ten injected errors.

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
