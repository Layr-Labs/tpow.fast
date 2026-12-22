# Give each closing visit a fresh word for publication and reuse

## Hypothesis

The regular closing exchange in
[dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
keeps one cumulative counter per row.
A late receipt, a producer checking for reuse
and the following publication can all touch
the same word. A fresh address removes that
same-word overlap and makes both comparisons
constant. Adjacent words can still share
cache lines.
The change adds address arithmetic and 342016
bytes of cleared storage per closing launch.
Either cost could erase any gain. The goal is
to save 8.615 ms against PR 982 in a full trial.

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
| [08f82aab](https://github.com/Layr-Labs/tpow.fast/actions/runs/50948305181) | 1300.930 | 6964.228 | 1409.19 | 368.06 | 0.2536 |
| [adac9a99](https://github.com/Layr-Labs/tpow.fast/actions/runs/50951315519) | 1301.027 | 6963.710 | 1410.61 | 367.56 | 0.2084 |
| [96840cd8](https://github.com/Layr-Labs/tpow.fast/pull/1007) | 1301.907 | 6959.004 | 1419.12 | 367.46 | 0.4397 |
| [1d4e216d](https://github.com/Layr-Labs/tpow.fast/pull/1010) | 1300.060 | 6968.892 | 1406.96 | 368.42 | 0.0811 |

I compared dadon's PR 1001 with the parent.
It used epochs of 32 and a different acquire
sequence. PR 1005 also changed the amount of
work moved to the primary grid. I kept the
original acquire loops, workload split,
publication scheme, projection and host
sources of PR 982. The CUDA 12 mask fallback
is from my PR 991.

[PR 1007](sharedvisitresult.md) put opening
publications and receipts in a single word for
the same visit. I restored the original opening
arrays after that run. I also restored the
weight of three and the individual releases on
the last visit after [PR 1010](bothfinalsresult.md).
Here I isolated the counter layout in the
closing pipeline.

## Order and bounds

For row r in 0 through 3 and visit i, the
index is 21408r+i. Even a full bundle at
81 grids uses only 20741 words per row.
The last word of the regular array has
index 85631 and both supplemental arrays
follow it. Each supplemental array has
2592 elements. The allocation and clear
both cover 90816 words. All starts are
aligned to 128 bytes.

All groups store before their publication.
On ordinary visits the producer's next
step zero precedes the report for the
previous visit. Warp eight waits for all
384 threads while the other warps arrive.
Thread 256 adds three to the previous
visit's word. On the final visit each
group uses its original 128-thread barrier
and releases one contribution.

All sixteen producers must contribute
before the first reader sees 48. A reader
checks the counter with an acquire and
uses the asynchronous proxy fence before
starting its transfers. The receipt belongs
to the current visit. It follows the
transfer of all six shared bands. A reader
can legally see more than 48 when another
reader has already finished its transfers.

A writer about to overwrite the shared bands
must see all sixteen receipts. It therefore
checks for 64 on the prior visit at step 14.
There is no carry or reset within the launch.
The next launch clears all words after the
previous stream work completes. The two
supplemental counters keep their own rules.

## Checks

I replayed 3402324 row visits at bundle
lengths from one through 81. Writer order
and receipt order varied. Each group tagged
the panels it wrote. I checked 54447552
publications, 54437184 receipts and 5225969664
panel reads, including 28918678 delayed tails.
The replay rejected fourteen damaged cases
including incorrect strides, missing arrivals,
wrong reuse and out-of-range addresses.

The dependency walk caught all 27 damaged
cases and drained at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

I compared four address expressions in
reduced builds. Grouping the row and visit
indices before adding the base gave the
shortest primary closing body. In the full
CUDA 13.4.92 build that body has 3272 slots
and 164 registers, up 16 slots and down two
registers from PR 982. Only the three closing
bodies changed. Both CUDA 13.4.92 and CUDA
12.8.93 builds have zero stack and local
bytes. I checked four compiled publication
sites and six wait sites per build. The
checks detected all 16 publication and 27
wait mutations on each build.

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
