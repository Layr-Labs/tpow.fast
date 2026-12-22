# Use one counter per opening strip for publication and reuse

## Hypothesis

I started from [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
Each of the four rows in the online opening
uses two counter arrays, one to publish the
activation and one to permit reuse. Each
visit is used once per launch. The sixteen
reader blocks already wait for the full count
of 48 before they use the data. I send each
reader's release back to that word and wait
for 64 before reuse two visits later.

At 81 grids this takes the regular opening from
171072 active words to 85536. I kept the original
allocations and clears for the other launch modes.
The intended saving is fewer distinct cache
lines and less address calculation. The wait
counts, number of atomic additions, and transfer
schedule remain unchanged. Sharing a word can
also increase contention. The unmodified parent
needs to save 8.615 ms to cross the current gate.

## Comparison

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
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |
| [2a7a617b](https://github.com/Layr-Labs/tpow.fast/actions/runs/50936801043) | 1302.517 | 6955.747 | 1408.58 | 367.67 | 0.5386 |
| [24756608](https://github.com/Layr-Labs/tpow.fast/actions/runs/50941425537) | 1296.053 | 6990.434 | 1399.66 | 369.66 | 0.2929 |
| [f4e59ca7](https://github.com/Layr-Labs/tpow.fast/actions/runs/50943367677) | 1297.705 | 6981.538 | 1405.14 | 368.89 | 0.2210 |
| [115fe2b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50945002905) | 1300.219 | 6968.036 | 1407.57 | 368.34 | 0.6007 |
| [5499de5a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50946698956) | 1300.095 | 6968.703 | 1409.19 | 368.15 | 0.4930 |
| [c3f7c383](https://github.com/Layr-Labs/tpow.fast/actions/runs/50890601952) | 1298.865 | 6975.301 | 1419.73 | 367.56 | 0.6871 |
| [870ce40b](https://github.com/Layr-Labs/tpow.fast/actions/runs/50950433831) | 1302.557 | 6955.530 | 1408.38 | 367.61 | 0.6586 |

The [eight-counter variant](evencountersresult.md)
kept only two words per row and needed epoch
arithmetic and growing thresholds. I kept one
word per visit here. The closing pair's six-band
exchange keeps its original cumulative epochs.
PR 1004 kept the same GPU source and changed
the host and permutation setup. I used the
parent's setup and original projection resets.

## Correctness

The stream clears both arrays before it signals
the other launch streams. For the online path
the word index is 21408 times the row plus the
visit. There are at most 21384 visits. A row
has a 24-word gap before the next row. Both
arrays are disjoint from the supplemental and
admission words. Every prefilled launch still
uses four times the visit plus the row, with
two separate arrays and thresholds of 48 and 16.

In a regular online visit, the stores of the
three producer warpgroups precede their joint
release addition of three. At the final visit
each group releases one. No reader can return
a credit until an acquire has observed at
least 48 and the copy of the last panel has
arrived. Consequently the first 48 increments
in value come from producers. A late observer
can see other readers' additions, all part of
the same sequence of atomic updates. The
asynchronous proxy fence stays on the reader
side. There are 16 readers and none issues
more than one release, so 64 implies every
reader has completed the input copies.
No other visit can contribute to that word.

## Checks

I replayed shuffled writer completions and
reader releases for online and prefilled lengths
one through 81. I checked 6908004 row visits,
219371328 publication operations, 110528064
receipts and 6906708 page reuses. The simulator
checked each reader against every column and
warpgroup tag, for 5305347072 comparisons.
There were 52604640 online cases where earlier
reader additions were already visible. The
checker caught twelve corruptions including a
missing final publication, an early return,
wrong thresholds and a mismatched reuse address.

I compared seven counter address layouts. I
selected sequential addresses within each row.
Interleaving parity or groups of four across
segments added eight to 24 static slots to
the regular opening kernel in the CUDA 13
probe. In the full CUDA 13 build only the
three opening kernels change. Each retains
the parent's instruction count and register
count. The CUDA 12 build also uses the PR 991
route mask permutations which clear a 40-byte
stack frame in the closing kernel.

| CUDA | Opening 4 by 4 slots | Opening 4 by 2 slots | Opening side slots |
|---|---:|---:|---:|
| 13.4.92 | 4360 | 1624 | 8048 |
| 12.8.93 | 3400 | 1664 | 8544 |

In each build I located nine compares against
48 and one against 64 in the three opening
bodies. I checked the device loads, invalidations,
back edges and the asynchronous proxy fences on
the publication waits. The checker caught 49
damaged sequences on each build. Both builds
have zero stack and local bytes.

The host loop, address replay and dependency
model extract identically to the six-band
controls. The dependency check drained at one,
eight and 81 grids and detected 27 errors.
The change preserves both dependencies
between publisher and reader. I checked the new
word and both thresholds separately above.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

The six-band counter and address replay through
length 81 checked 3402324 rows and 5225969664
panel reads. The test detected eleven injected
errors.

I checked the four compiled weighted publication
sites on each build and caught 16 incorrect
sequences per build. The independent small pair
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
