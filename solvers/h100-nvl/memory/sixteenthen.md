# Use one opening counter for sixteen publications and sixteen returns

## Hypothesis

I put all 32 credits associated with an
online opening visit in one word. One fresh
word per row and visit replaces two, halving
the active regular counters from 137280 to
68640 per full online batch. I kept the
prefill allocation and skipped the second
array in the online clear. The target is
to save about 0.05% or 3.5 ms per trial
by reducing counter traffic. A potential
cost is extra contention as the last few
readers check the same word that the early
readers are updating.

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
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [6e9f2f4a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50985247328) | 1303.817 | 6948.810 | 1417.09 | 367.42 | 0.6989 |

I verified the ten sources in PR 1052. The measured
rates were 1309.123, 1304.340, 1300.011,
1303.817 and 1302.274 TOPS. That worker posts
three on each publication and one on each
receipt, in separate arrays.

My [PR 1007](sharedvisitresult.md) combined
them at thresholds 48 and 64 on the 81-grid
worker. It scored 1301.907 TOPS.
My [PR 1010](bothfinalsresult.md) used unit
increments and a single publisher on the
last visit but with separate opening words.
It scored 1300.060 TOPS. Here the two changes
go together with one fresh word and a
shorter clear on the 65-grid worker.
I kept the sixteen-strip W order of PR 1052
and used the CUDA 12 fallback unrolling from
[PR 1059](stripneighborsresult.md).

## Ordering

Each of the sixteen producer blocks completes
its three warpgroups at barrier five. The
publishing warp is warp four. Lane zero adds
one with GPU release scope, including on the
last strip. The sixteen consumer blocks must
each observe at least 16 before initiating
the transfers. No receipt is possible before
all producers have posted, so a reader that
observes 17 through 31 has also observed a
complete publication. The GPU acquire and the
proxy fence still precede the dependent copy.

Each reading block adds one to that same
word after the wait for its final copy.
The next writer using the same physical
slot waits for 32 on the word from two
visits earlier. The two physical slots use
distinct visit words. The early visits
skip this wait. The final set of receipts
does not require another writer.

The prefilled case retains 48 independent
producer posts and 16 receipts in a second
array. The supplemental and input counters,
admission words and the entire closing
pair keep their original layout.
A row of counters has a stride of 17184
words, of which at most 17160 are in use.
The active online clear goes from 1100040
bytes to 825096 bytes per launch. Prefill
still clears the entire allocation.

## Checks

I compiled five alternate mappings of the
low visit bits, plus separate tests of
triple and single increments on
the plain row layout. The five alternates
added 8 to 16 instruction slots to the
primary opening worker. I kept the plain
row order. On CUDA 13.4.92 only three of
57 kernel bodies changed, with identical
lengths and register counts to PR 1052.
The primary worker uses 158 registers
and 3744 slots. The mid and side workers
use 158 and 162 registers respectively.

On CUDA 12.8.93, unrolling the opening
loop by two removes the control's 32-byte
frame, with 156 registers in the primary
worker. Six bodies changed on CUDA 12.
Both builds have zero stack and local
bytes in all 57 bodies. On each I checked
the loads, back edges, count comparisons,
acquire invalidations and proxy fences
at ten wait sites. The test detected all
49 mutations. An independent check of
eight publication sites caught 32 more
changes. The reset and reduction replay
caught 144 changes on each toolkit.
The CUDA 13 accumulator and bias replay
caught all 264 injected defects.

I randomized warpgroup completion and
reader order over 4461860 row visits for
all 65 grid counts, including the prefilled
path. I checked 141685440 publications,
71389760 receipts and 3426708480 reads of
tagged output regions. All 15 defects were
detected, including reuse of the wrong
visit, clearing a word beyond the online
range, and treating the last online visit
as a prefilled visit.

The routing replay covered 405504 cases
and caught eight errors. The supplemental
test replayed 2172032 closing block visits
and 34752512 stages, including the 8 KiB
projection overwrite and next X repair.
It caught 16 faults.

The host, address, closing and graph tests
match the earlier generated test programs.
The graph counts publications and receipts
independently. The replay above checks
how they share a word.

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
as one completed block on both regular paths. It detected
27 injected errors at one grid. The clean
graphs drained at one, eight and 65 grids.

| Pair at 65 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 873238080 | 1493398608 | 3294336 |
| Closing | 845041600 | 1480505434 | 3207996 |

The arithmetic check interpreted the vector loads
and stores as ordered copies. The second run exercised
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
