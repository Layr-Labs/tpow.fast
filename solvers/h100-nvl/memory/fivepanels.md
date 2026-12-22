# Keep five weight panels through each turn in the 48 primary L3 blocks

I want to save energy on the first half of the closing
pair. The 48 blocks that only produce L3 do not run the
projection and can tolerate a longer handoff than the
L4 consumers. I tested whether their extra time is
enough to retain a fifth weight panel. The projection
and every other worker keep their existing schedules.

Newjordan previously tried five panels across three
layers ([6b095cd0](https://www.yukon.org/tpow-fast), 1237.690 TOPS
versus 1257.701). Akki-rock05's decoupled half-panel
schedule reached 1248.369 TOPS. Both timings caution
against putting narrow steps on the critical path.
Here I use whole weight panels, preserve the two online
pairs and restrict the change to three 4 by 4 clusters
in the second pair on CUDA 13. The potential gain is
small. The additional handoffs could outweigh it.
My [request grouping trial](https://github.com/Layr-Labs/tpow.fast/pull/1033)
measured 1299.464 TOPS without reducing bytes.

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
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [f39f874c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50928514982) | 1303.254 | 6951.810 | 1412.43 | 367.02 | 0.5549 |
| [36f3bc11](https://github.com/Layr-Labs/tpow.fast/actions/runs/50933058389) | 1304.268 | 6946.404 | 1419.12 | 366.75 | 0.4775 |

## Layout

Each field of 112 KiB holds two 24 KiB activation
panels followed by two 32 KiB weight panels. Call
the field selected by visit parity A and the other
one B. Swap A and B at each turn.

Steps 0 and 1 use one panel each. Steps 2 through
15 use two each. Steps 16 and 17 use one each.
The forward order is 0, 1, (2,3) through (28,29),
30, 31. The reverse order is 31, 30, (28,29)
through (2,3), 1, 0. Products and accumulation
remain exact. The sum of absolute products for a
4096-element signed int8 dot cannot exceed 67108864.
Adding the accumulator offset still fits int32.
The original bias and quantization follow the dot.

At step 14 both panels go to A, at 15 to B.
At step 16 I overwrite the first X of A and only
the W in A indexed by visit parity. At 17 the
other X in A and the first 32 KiB of B receive
data. This lets both W in B survive alongside
one from step 14 and the final two weights.
On the next visit I reuse the last two in reverse
order. I keep both step 15 weights at step 2
and one of the step 14 weights at step 3. The
first visit loads every panel.

For absolute step s = 18 * visit + t, the ready
barrier is s mod 2 with phase floor(s/2) mod 2.
The release barrier is s mod 4. Before reusing a
slot the issuer takes the return for r = s - 2
from r mod 4 with phase floor(r/4) mod 2. This
keeps consecutive uses of retained weights on
distinct release barriers. Resetting phase at
each turn would be wrong with nine uses per slot.

I send a quarter of the X bytes from each column,
6 KiB on a narrow step and 12 KiB on a full step.
The W issue mask omits exactly the retained panels.
The byte count includes one bias copy on the first
visit at step 2. I still retire all reads and return
the same credits per step. The issuer joins the
last ready barrier after checking space in Y3.
The next publication still takes place after
the first matrix commit of the next visit.

## Traffic on the 48 blocks at 81 grids

| Count | Prior | Candidate |
|---|---:|---:|
| Activation multicasts | 15929088 | 17920224 |
| Weight multicasts | 6969024 | 6720144 |
| Return arrivals | 79645440 | 89601120 |
| Activation source bytes | 195736633344 | 195736633344 |
| Weight source bytes | 228360978432 | 220205678592 |

These are request counts. The 248880 weight copies
saved are each 32 KiB at the source with four
destinations. I do not assume any HBM hit rate.

## Verification

A host model tracked every KiB across 20741 visits.
It caught a duplicate pair at the start of the reverse
body in an early prototype. I fixed its first pair
to start at 28, then repeated the entire replay.
It checked 7964544 descriptor pairs and 103700
retained weights per block, detecting all twelve
injected faults. The extracted copy routine passed
a separate check of all 48 ranks with byte counts,
multicast masks, source and destination addresses,
credits and policy, catching nine injected faults.
A direct numerical test of the new panel order used
24576 signed dots including extreme inputs and
3145728 K32 sums. It matched the int64 reference
and caught three additional faults. These tests
used bounds and undefined behavior sanitizers.

Of the 57 kernels on CUDA 13.4.92, 56 remained
byte-identical to PR 982. The primary closing
kernel kept 166 registers and shrank from 3256
to 2984 slots with the central two steps unrolled.
The six static groups of 4, 4, 8, 8, 4, 4 large
L3 operations give 128 at runtime after seven trips
through the middle pair. L4 still issues 128 and
the projection eight smaller operations. Both
builds have zero stack or spills. CUDA 12 uses
the existing schedule with the mask fallback
from PR 991. All 57 kernels in this build match
my PR 1015.

The projection operand trace caught 264 injected
errors on CUDA 13. The disassembly checks of
128 resets and 16 projection reductions caught
144 omissions in each build. The publication
checks caught all 16 errors per build.

The unchanged strip replay matched 3402324 rows,
54447552 publications, 54437184 receipts
and 5225969664 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 81 grids.

| Pair at 81 grids | Slots | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1184404288 | 1925811306 | 3997500 |

The independent small pair
model covered 202752 cases and detected five
errors. I checked 73101 admission cases.

The host simulator covered 1290813 calls, including
391911 online starts and 445630 replays. The
reference address replay checked 56111616 hidden tiles,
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
