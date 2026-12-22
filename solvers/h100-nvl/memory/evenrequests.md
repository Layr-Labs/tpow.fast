# Balance the weight requests within neighboring rank pairs and activation rows

## Hypothesis

I balanced the weight requests in the
four-by-four clusters. On a stage that
reloads both operands, each neighboring
rank pair now requests 56 KiB. Previously
four pairs requested 88 KiB and four
requested 24 KiB. This may reduce the time
waiting for the last multicast. A gain of
two cycles on each of fourteen reloads
in both pairs would save about 4 ms per
trial. I do not assume rank neighbors
map to adjacent SMs.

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
single 32 KiB weight request. The smaller
batch in [PR 1073](fullrowstrideresult.md)
measured 1298.807 TOPS.
The [four-commit test](fourcommitsresult.md)
measured 1297.773. I verified the 440 files
and recomputed 1299.054, 1294.195, 1297.636,
1298.554 and 1297.773 TOPS. I dropped that
combination and kept PR 1052's original
commits and waits.

The [earlier assignment](rankpairsresult.md)
changed logical rows under a fixed weight
schedule. It lost 3.720 TOPS. Here the
issuers alternate by slot, logical rows
remain fixed and every rank still sends
[five credits](fivearrivalsresult.md).

## Assignment

On CUDA 13 the new slot bit is the XOR of
the low two rank bits. Equivalently, it is
the parity of all four bits of the logical
row and column combined. The panel within
the stage still comes from the low row bit.
For either slot this gives two issuers per
row, two per column, one per consecutive
rank pair and two different weight panels
per column. Each rank sends one 12 KiB
X slice. Eight senders add 32 KiB each.
The total remains 448 KiB for the cluster.
Holding the previous weights still suppresses
all eight W requests.

The four ranks in a column differ by XOR
with 0, 1, 14 or 15. Flipping both low bits
preserves the issuer slot. I used 0 and 15
for the matching pair and 1 and 14 for
the other pair. Lanes 2, 3 and 4 continue
to acknowledge the three other X senders.
The two outside lanes select the W senders
on each slot. A W sender gets seven
arrivals, including its own. The remaining
senders get three each.

## Checks

I compiled five alternatives. The lookup
table kept the main opening and closing
kernels at 3744 and 3040 instruction slots,
using 158 and 163 registers. These were
the only two changed CUDA 13 bodies.
CUDA 12 keeps the static weight schedule
and twofold opening unroll from PR 1059.
All 57 bodies used zero stack and local
bytes on each toolkit.

I independently decoded the table and
checked the barrier counts, sender tests
and peer codes in the CUDA 13 assembly.
The test caught 16 table mutations and
43 instruction mutations. The rank replay
covered all 224 primary rank and slot
combinations on each compiler path. It
checked 1120 CUDA 13 and 1232 CUDA 12
credits. The first test confused incoming
and outgoing counts on CUDA 12. I corrected
that expectation against the peer masks and
reran both. Each caught ten errors.

I checked eight publication sites on both
toolkits and caught 32 mutations per build.
The reset and reduction checks caught 144
per build and the CUDA 13 accumulator and
bias replay caught 264 more. I ran the
dependency tests once with the two rank
bits and again with the table. Both matched
the independent logical parity formula.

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
