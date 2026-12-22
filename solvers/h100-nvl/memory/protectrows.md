# Use normal L2 priority for the two supplemental L3 rows

## Hypothesis

Each supplemental L3 row serves eight visits
to L4. I gave the stores normal L2 priority
to improve the chance of keeping that row
until the last visit. A full batch writes
2060 rows at 786432 bytes each, about 1.51
GiB. Saving a write and a single read for
one fifth of the rows would avoid about
3 GiB over five full batches, or about
1.6 ms of traffic at 2 TB/s before overlap.
A higher priority may also displace weights.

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
its six-band overlap, 65-grid layout and
8 KiB repair of the supplemental activation
panel. I restored the weight routing after
[my PR 1078](evenrequestsresult.md).

I also verified the ten PR 1074 files from
[dadon](https://github.com/Layr-Labs/tpow.fast/pull/1074)
and recomputed the rates from its
[official timings](https://github.com/Layr-Labs/tpow.fast/actions/runs/50998523845).
They were 1300.512, 1298.128, 1299.090,
1301.091 and 1300.358 TOPS. That result
also included changes to supplemental work
assignment, CPU scheduling and accumulation.
I isolated the cache priority to check it
independently against PR 1052.

## Scope

The specialized side path for the closing
pair uses the L3 epilogue for the extra
rows. Its stores keep the L1 no-allocate
hint and switch from evict-first to normal
L2 priority. The two rows occupy 1.5 MiB
starting at the 6 MiB boundary. Successive
groups of eight visits alternate between
them. Each 48 KiB panel contains two 24 KiB
halves. The physical locations, handoff,
fences, L4 loads and regular stores are
unchanged.

## Checks

I checked all 101253120 vector store
positions and the same number of read
positions across 2060 rows against an
independent layout. The check caught eight
injected faults.

Relative to PR 1052, all 56 other CUDA 13
bodies matched exactly. The remaining one
kept 161 registers and 4672 instruction
slots. Byte 38419 was the only change in
its code. The policy constant in instruction
2401 changed from 0x120 to 0x160. I traced
the descriptor to eight vector stores and
checked the other eight stores. The test
caught 21 injected errors. Removing the
hint instead changed the instruction order,
so I left the descriptor in place.

I kept the twofold unroll of PR 1059 for
the general CUDA 12 opening to avoid a spill.
The separate side path is specific to CUDA
13. I checked eight publication sites on both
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
