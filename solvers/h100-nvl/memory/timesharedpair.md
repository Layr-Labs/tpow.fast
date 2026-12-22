# Share the closing projections between the original two pairs

## Work assignment

I kept the number of regular visits in
[PR 980](twoclosingpagesresult.md) but removed
both its extra blocks and its long queue.
That run took 33.270 ms longer than
[PR 915](returneightresult.md) and gave up
16.01 MHz at the reported clock. It stored
512 diverted strips for the end of the run.
One write and one later read of each such
strip represents 768 MiB per full bundle.
If the storage misses cache, the extra traffic
could cost several milliseconds across the
trial. Draining the queue could also hold up
the last pair. I want to recover both costs
while keeping 128 visits of separation between
the regular writers and projection blocks.

There are now exactly 132 blocks. Each of the
64 regular L3 workers does 8258 visits and
each regular L4 worker does 8130. They keep
their weight columns. A four-strip group goes
to the side workers at position 16 in each of
the first 128 periods of 64 writer visits.

Both remaining pairs do 8128 visits. In a
typical period one pair writes six strips
at eight visits per strip. The other pair
projects these same strips. Both then project
four diverted strips at four visits each.
The former writer takes columns 8 through 15.
The other pair takes columns 0 through 7.
The final period has four ordinary strips
and eight diverted ones. This gives both
pairs 6080 ordinary and 2048 diverted visits.
The last visit always performs a projection.
The split covers all 33792 strips.

## Controls

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [050dc475](https://github.com/Layr-Labs/tpow.fast/actions/runs/50926759673) | 1295.123 | 6995.458 | 1391.96 | 369.48 | 1.0021 |
| [27f28f4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/50929591291) | 1297.097 | 6984.807 | 1397.64 | 368.67 | 0.1753 |

The earlier experiments with unequal work
scored 1247.455 TOPS in [1411d36d](unequalvisitsresult.md)
and 1267.890 in [8298cdae](moreprojectionresult.md).
The closer comparisons are the runs diverting
part of each group in [41e4240f](delayedgroupsresult.md)
at 1286.241, [ded15fec](deferredweightsresult.md) at
1289.329 and [9eaec7c0](splitstripsresult.md) at
1290.132.

## Reuse and ordering

The 6 MiB main ring and two alternating side
slots keep their addresses. Two new 3 MiB
pages hold successive groups of four diverted
strips. The producers publish after all three
warp groups finish writing. Each diverted
strip has 48 producer increments. Each of the
four readers returns one credit on receipt
of the final copy of its last column in that
strip. The next producer waits for all four
credits before recycling it. The regular ring
uses sixteen returns per strip.

On the switching pair the two paths use the
same K order, weight exchange and transfer
slots in the matrix loop. The weight, bias,
input and final store depend on the assignment.
A writer waits for the previous two readers
of the same side slot before its final stage
can issue. It publishes the strip at the next
group boundary, including the boundary into
the diverted interval. A writer skips the W5
transfer and gives back the second slot itself.
It skips a multiple of eight such transfers.
The visit parity therefore still gives the
W5 barrier phase for each projection.

## Tests

I ran a host replay of the actual address
expressions against independent strip lists
for every grid count from 1 through 32. The
replay counted 8921088 output tiles per layer
and 285474816 input panel addresses for L4.
The largest exclusive end offsets were
15728640 and 26575110144 bytes for the two
input spaces. All twelve injected errors were
detected. Each build path covered 613440
accepted and 613440 cancelled assignments
across the 720 side and 5040 main permutations
tested independently.

At 1, 8 and 32 grids both issuer models
drained. The largest graph had 418649088
nodes, 727247352 edges, 1590096 posts and
523888 returns. The test checked 1589316
ordering relations. All fourteen one-grid
faults caused a cycle or count mismatch.
The separate admission test ran 73101 cases.
The paired return check covered 202752 thread
cases and detected its five injected errors.
Both host reference checks matched 512 digests
each, eight standard vectors, six activation
prefixes and three extra Rust digests.

I compared a complete 192-row example through
both hidden layers with 64-bit dot products.
The test exercised both visit parities, signed
extremes, the first prefetched bias pair and
the offset correction. The 1572864 activation
bytes and 6144 projections matched, including
a shuffled order of the 16 partial sums.
The largest possible absolute sum at any K
prefix is 4096 times 16384. With the current
0x002a8000 offset this fits signed 32 bits.

I compared the two full builds with PR 915.
In each case 54 of 57 bodies match. CUDA
13.4.92 uses 163, 154 and 168 registers for
the square, middle and paired closing kernels.
The instruction counts including padding are
3368, 2352 and 4304. CUDA 12.8.93 uses 166,
156 and 168 registers with 3216, 1696 and 4016
slots. Both builds have zero stack and local
bytes. Keeping only one bias pair prefetched
and reading the block rank at its points of
use avoided spills seen on earlier versions.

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
