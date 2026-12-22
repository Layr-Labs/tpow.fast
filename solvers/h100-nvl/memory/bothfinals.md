# Publish once per writer block through the final strip of both pipelines

## Hypothesis

I combined the single publication through
the final strip in [my PR 978](sixteenpostsresult.md)
with the online opening and six-band ring
in [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
The original control issues a single addition
of three after the previous row's stores,
then falls back to one release per warpgroup
on the final strip. The new path uses the
same block publication in both places. The
publishing warp remains warp eight.

This removes 128 global additions from the
end of each online opening and another 128
from the end of each pipelined closing launch.
Only the last visit saves atomic operations
relative to PR 982. The regular additions
and the feedback now all use one as the
increment. I wanted to check instruction
scheduling and register use as well as end
effects. The extra barrier on the last visit
can offset the smaller number of releases.
The current gate is 8.615 ms faster than
the median of PR 982.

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

I kept the original acquire loads in both
pipelines and five diverted L3 visits per
closing launch. PR 1001 also uses a 32-count
epoch and changes the polling. PR 1005 changes
the number of diverted visits and projection
initialization among other changes. I retained
the projection, predicates and host work of
PR 982 with the existing CUDA 12 mask fallback.

## Order

The regular producer commits step zero of its
next visit after storing the previous result.
Every thread participates in barrier 5 with
a count of 384. Eleven warps arrive and
continue. Threads 256 through 287 wait for
all arrivals. Thread 256 publishes all stores
with a GPU-scope release. The final visit uses
that operation immediately after its stores.
It reaches the cluster exit barrier only after
the last publication. The issuing warp remains
free to schedule the next transfer.

In the online opening the counters for
publication and receipt remain separate and
indexed by visit and row. Both require 16.
The publication wait includes an asynchronous
proxy fence. The receipt wait still runs two
visits later. The prefilled opening keeps
48 producer contributions and 16 receipts.

In regular closing visit i the initial counter
value is 32i. All sixteen blocks must publish
before the first reader can return a credit.
A reader waits for 32i+16, including an
asynchronous proxy fence, then returns one
after the last shared input band has been
copied. The next producer waits for 32i+32.
No reader can reuse later arrivals to make
an early store safe. The physical arrangement
and all separate supplemental counters stay
unchanged.

## Checks

The opening replay randomized writer completions
and receipt order over 6908004 row visits including
prefilled openings. I checked 219360960 publication
operations, 110528064 receipts and 5305347072
reader comparisons against column and group tags.
It caught all twelve injected errors.

The closing replay tested 3402324 rows,
54437184 publications and the same number of
receipts. All 5225969664 panel reads matched
the expected writer tags and eleven damaged
cases failed.

The dependency walk includes the final arrival of
all groups before the last joint publication.
It detected all 27 injected faults and drained
at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188992 | 1861004880 | 4105344 |
| Closing | 1052989376 | 1844921434 | 3997500 |

I tried four publishing warps in reduced builds and
kept warp eight since each had the same register
counts. Both full builds change six of the 57
bodies. All six retain their original instruction
and register counts under CUDA 13.4.92. Under
CUDA 12.8.93 I kept the mask fallback from PR
991. Both builds have zero stack and local bytes.

I checked eight compiled publication sites on
each build and detected 32 damaged sequences.
The opening wait check covered nine publication
loads with proxy fences and one reuse check and
caught 49 altered sequences per build. The independent small pair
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
