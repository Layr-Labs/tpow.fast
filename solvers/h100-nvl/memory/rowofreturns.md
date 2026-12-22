# Return four closing input credits on the next slot acquisition

## Hypothesis

Each visit to the regular closing worker in
[dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
requires 64 blocks to return their input credits.
Each block waits early for the last shared input
copy before returning one credit. The four readers
in each cluster row also tell each other when the
matrix slot is free. I reused those notifications
to return four credits with a single global addition.
In a full 81-grid batch the regular readers perform
331856 additions in place of 1327424.

The exchange can save time on four busy counter
lines and free the issuer to finish step four
without a second input wait. It can cost time
through stronger cluster ordering and a later
return. The PR 982 median needs to drop by
8.615 ms to pass the current promotion gate.
That is about a quarter of a percent of the
closing half if the opening is unchanged.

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
| [907ef2e9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50939911886) | 1301.361 | 6961.921 | 1409.59 | 366.98 | 0.7100 |
| [24756608](https://github.com/Layr-Labs/tpow.fast/actions/runs/50941425537) | 1296.053 | 6990.434 | 1399.66 | 369.66 | 0.2929 |

[PR 989](https://github.com/Layr-Labs/tpow.fast/pull/989)
separates the two pages. My
[eight-band test](onlineeightresult.md)
kept a shared section and moved its return
later. I kept the six-band footprint and
address functions of PR 982 here.
An earlier [row test](https://github.com/Layr-Labs/tpow.fast/pull/964)
grouped the reads of the publication counter
and added three cluster notifications per row.
That scored 1300.743 TOPS. Here every reader
still checks publication independently.

## Order and reuse

Each of the four regular clusters has one block
in ranks zero through three for each logical X
row. I use these four blocks as representatives.
Within the cluster, each block sends an empty
slot indication to all three other blocks in
the same row. The two additional column sends
are unchanged in number. All five sends for
step five use release ordering at cluster
scope. I used the ordering and scope rules in
the [NVIDIA PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-arrive).

Step five is the last step whose input aliases
the next visit. The block waits for that copy,
retires the matrix groups and signals the empty
slot after the release barrier. The representative
also waits on its local copy. When step six
issues step seven, it needs the slot freed by
step five. Its issuer waits on empty index one,
parity one, with a cluster acquire. This orders
the three incoming releases before its device
release addition of four. Four representatives
across the four clusters return a total of 16
per row. The 48 writer credits and the writer's
64-credit reuse test stay the same. The ten
remaining steps read disjoint panels. The
supplementary paths keep their existing returns.

The independent replay through length 81
checked 3402324 rows, 54447552 publications,
326623104 stores and 5225969664 panel reads.
The CUDA 13 model counted 13609296 return
additions and detected all 16 injected errors.
The CUDA 12 path counted 54437184 returns
and detected all eleven faults.

A separate dependency walk connected each
copy, retirement, release, receipt and reuse.
The 81-grid case checked 331856 local inputs
and 995568 remote signals to the representatives.
The one-grid negative suite caught all 31
grouped faults and all 27 independent faults.
The clean one, eight and 81-grid cases drained.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Combined closing | 1052989312 | 1841270954 | 3997500 |
| Independent closing | 1052989312 | 1844921370 | 3997500 |

## Compiled paths

I built the exact ten PR 982 solver sources as
the control. On CUDA 13.4.92, 56 of 57 bodies
match it. The square closing kernel keeps 166
registers. Its instruction slots grow from 3256
to 3328, with 13 memory barriers in place of 11.
A first version with stronger scope throughout
the worker had 53 barriers. I narrowed the
scope changes to this one release and acquisition.
I traced the rank test, arrival lanes, parity
retry, cache invalidation, release and increment
in the compiled square path. The instruction
checker rejected 39 damaged sequences.

CUDA 12.8.93 spilled in the combined loop. I
kept its independent returns and the mask
permutations from PR 991. On that compiler
55 of 57 bodies match PR 982. Neither candidate
build uses stack or local bytes. The paired
return simulation covered 202752 cases and
caught five errors. I verified the four compiled
writer sites per build and caught 16 damaged
sequences on each. I checked 73101 admission
cases at the aligned counter offset.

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
