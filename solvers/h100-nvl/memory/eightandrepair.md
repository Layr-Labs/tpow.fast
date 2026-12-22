# Share eight bands on the 65-grid layout with the 8 KiB repair

## Hypothesis

I reduced the active size of the regular
L3 to L4 ring from 4.875 to 4.5 MiB. This
saves 384 KiB of L2 space during the closing
pair. I expect at most a small improvement.
Avoiding 20 to 60 exposed cycles per closing
visit would save about 1 to 4 ms per trial.
The risk is delaying L3 by holding a row
two stages longer.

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
batch, the 8 KiB repair of the supplemental
activation panel, and the original weight
transfer sizes. The last stage of a visit
still uses the two final groups of four
matrix instructions. I reverted the split
copies and extra rendezvous tested in
[PR 1066](lastfourresult.md).
The [interleaved version](betweenweightsresult.md)
also missed the gate. I checked the 437 files
and recomputed all five rates of that run.
It measured 1298.121 TOPS against the
1298.860 TOPS control.

My [PR 915](returneightresult.md) used the
eight-band schedule with three publishers per
regular block. My [PR 978](https://github.com/Layr-Labs/tpow.fast/pull/978)
combined that schedule with a 32-count handoff.
Here I use it with PR 1052's single publisher,
65-grid batch and alternating supplemental pairs.

## Physical order

A pair of rows uses 48 pitches of 49152 bytes
in place of 52. Row pair p starts at pitch
48p. Even visits use offsets 0 through 31 and
odd visits use 16 through 47. The two rows
occupy adjacent 24576-byte halves. The high
sixteen panels of the even visit alias the
low sixteen of the odd visit. The other
sixteen on each visit remain private until
the corresponding parity returns.

The even L4 order begins at panel pair 15
and descends. Odd visits start at pair 1,
then 0, 3, 2 and so on. In both cases the
first eight stages finish all shared reads.
The elected issuer now waits after issuing
stage 7 and committing stage 6. It checks
phase 1 of slot 1, replacing phase 0 at
stage 5. Only the transfer must have reached
the local buffer before the reader returns
the credit. The pending matrix operations
continue on that copy.

There are sixteen writer publications and
sixteen reader receipts per row and visit.
The next writer waits for the full count.
The read of the next visit still waits for
the next sixteen publications after the
stage 15 transfer. I kept the all-thread
writer fence and the read-side proxy fence.
The disjoint supplemental area starts at
the old 6 MiB boundary. Neither the allocation
nor the number of copies changed.

## Checks

I kept the PR 1052 CUDA 13 opening. On CUDA
12 I used the twofold unroll of PR 1059 in
the general opening loop to avoid a spill.
On CUDA 13 only three closing bodies changed
among the 57 kernels. The main one grew from
3040 to 3048 slots and held 163 registers.
On CUDA 12, 48 of 57 bodies matched the
original and the main closing kernel stayed
at 168 registers. Neither build used stack
or local memory.

I checked the stage 6 comparison, branch
predicate, slot 1 phase bit, retry loop,
fences and credit in the primary L4 assembly.
The check caught 17 mutations per build.
I also checked eight publication sites
and caught 32 instruction mutations on each
compiler. Together the reset and reduction
checks caught 144 changes per build. On
CUDA 13 the accumulator and bias replay
caught 264 more mutations.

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
