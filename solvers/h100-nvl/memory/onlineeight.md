# Shorten the closing ring on the 81-grid online worker

## Hypothesis

I started from [dadon’s PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
and applied the eight-band layout from
[my PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915).
The two row pairs in the final exchange now have
48 panels each in place of 52. This reduces the
occupied portion of the regular array from 4992
to 4608 KiB. The same allocation is also used in
the first two layers, so its capacity stays at
6144 KiB.

A smaller footprint could help the next weights
and the unwritten portion of the opposite page
stay in cache. It also delays the return by
two K256 steps. The changed wait runs after
step six and checks the incoming copy for step
seven before returning the page. I kept the
later wait on the next visit after step fourteen.
For the 6946.404 ms parent, a reduction of
around 0.25 percent in the closing half would
save the 8.615 ms needed at the current cutoff.
The clocks in the parent and the other 81-grid
measurement below differ by over 10 MHz. No
such gain can be inferred from that comparison.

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

I built the exact ten solver sources from PR 982
with both compilers. The [PR 986 run](https://github.com/Layr-Labs/tpow.fast/pull/986)
keeps the GPU sources and changes the host
implementation. I retained PR 982’s host code.
My [earlier 81-grid test](longerwindowresult.md)
scored 1300.294 TOPS with a three-grid opening.
PR 982 can go
straight to a full window when the following
full batch remains available even with the
maximum host suffix. Four full windows then
leave 88576 units before the host suffix.
The short opening on this branch takes one grid.

## Order and reuse

In the first layer and the third layer the first
warp of the third warpgroup waits on barrier five
with all 384 threads. Lane zero adds three to the
publication count. The other warps arrive without
waiting. The final visit publishes separately from
each of the three groups. The regular closing
counter progresses through 48 writer credits and
then 16 reader credits. The last reader transfer
of a shared panel completes before the return.
The remaining eight K256 steps touch independent
panels. For each adjacent pair of visits I checked
the actual producer and consumer address functions,
including the parity change in the return wait.

The 81-length replay covered 3402324 rows and
54447552 publications including the final visits.
I observed 54437184 returns, 326623104 stores and
5225969664 panel reads. All eleven injected faults
were caught. An independent dependency walk
included the two input sweeps, the three-group
release and the two physical matrix slots. At one
grid, all 27 injected faults triggered an incorrect
count or a cycle. The unmodified walks drained
at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

## Compiler and arithmetic checks

CUDA 13.4.92 retains the parent’s constant tables.
The three closing bodies use 166, 154 and 160
registers in the square, middle and side paths.
All 54 other bodies match PR 982. On CUDA
12.8.93, PR 982 used a 40-byte stack in the
square closing kernel. I restored the register
permutation for the two multicast masks there.
Both routes give identical masks at every block
index. I checked the five active return lanes
and the alternating middle path against independent
sets of recipients. CUDA 12.8.93 matches 53 of
57 bodies in the control. Neither candidate
build uses stack or local bytes.

I checked the four compiled publication sites per
build. Each includes the 384-thread barrier,
thread 256, the value three, the release fences
and the global addition. The checks detected 16
damaged sequences per build. The separate paired
return simulation covered 202752 thread cases
and caught five errors. I checked 73101 admission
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
