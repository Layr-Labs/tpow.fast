# Fetch the first four L4 bias pairs before the step-fifteen stagger

## Hypothesis

The regular L4 projection has eight two-word
loads in a burst after the W5 request and
just before the final wait for the dot products.
Starting half of them earlier leaves fewer
loads to issue near the first conversions,
at the cost of longer register lifetimes.
Saving 50 to 120 exposed cycles per visit
on the closing path would be on the order of
3 to 8 ms per trial at 1.3 GHz. I needed
8.615 ms against PR 982 for the gate.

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
| [7f792831](https://github.com/Layr-Labs/tpow.fast/pull/1014) | 1300.226 | 6967.999 | 1407.77 | 367.82 | 0.2494 |
| [3fb7cfce](https://github.com/Layr-Labs/tpow.fast/pull/1017) | 1300.631 | 6965.831 | 1409.39 | 367.79 | 0.5200 |
| [35fd458d](https://github.com/Layr-Labs/tpow.fast/pull/1019) | 1298.939 | 6974.907 | 1403.51 | 368.67 | 0.2542 |

I started from [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
with the mask fallback for CUDA 12 in
[PR 991](onlineeightresult.md). I restored
six shared Y3 bands after [PR 1017](firsttworesult.md)
and 81 grids after [PR 1019](fortyoneresult.md).

In PR 1014 dadon moved eight pairs after the
stagger arrival but ahead of the group-two
waits. That trial also changed the first three
layers, the side paths and other details.
I used a separate location for a shorter
prefix in the main L4 path alone.

## Placement

The 64 routed L4 blocks keep their columns
throughout an online batch. They populate
bias bank zero at the beginning. On the first
visit the same stage barrier that protects the
early matrix inputs also covers that transfer.
No later visit rewrites the bias. I left the
supplemental pair on its alternating banks.
The first four pairs move to just before the
stagger of stage fifteen, after checking input
readiness and before issuing either matrix
group. Pairs four through seven remain after
the code that requests the projection weights.
Pairs eight through 31 are still read by
the conversion itself.

I compiled eight reduced designs. The four
positions were before the stagger, after the
first commit, just before the stagger arrival
and just before the W5 request branch. At each
I tested four and eight pairs. The primary body
had 3256 instruction slots with every placement.
The four-pair versions used 166 registers,
the eight-pair versions 168. I selected the
earliest four-pair placement. Its loads
all precede the synchronization in the
disassembly, preserving the original spacing
between the last two matrix groups.

## Checks

The full CUDA 13.4.92 build changed just one of
the 57 bodies. That body matched the reduced
one. The four leading shared loads occupy slots
2558, 2561, 2563 and 2564, before barrier four
at 2567. The remaining four occupy slots 2634
through 2637 before the final wait at 2638.
The slot indices start at zero.

I tracked the register contents on the main
path from the eight loads and the 24 later ones
through 128 IMADs and 96 byte permutations.
I checked the swapped bias pair for each
accumulator lane and the byte order of the four
input words at all eight projection instructions.
I changed each load offset, bias operand,
permutation selector and input quartet in turn.
The check caught all 264 errors in the new
build and all 264 in the PR 982 control.
This is a static test of the instruction stream.
It cannot measure hardware stalls.

Both builds had zero stack and local bytes.
The compiled publication test checked four sites
on each compiler and caught sixteen changes
on each. I replayed 49152 bias applications
for the 384 threads. I used the same generated
test programs to check the placements before
the stagger and after the first commit. Their
event, address, counter and host test sources
matched byte for byte.

The physical replay matched 3402324 rows,
54447552 publications, 54437184 receipts
and 5225969664 panel reads. It detected
all eleven injected errors. The event graph
caught all 27 damaged cases and drained
at one, eight and 81 grids.

| Pair at 81 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 1088188928 | 1861004816 | 4105344 |
| Closing | 1052989312 | 1844921370 | 3997500 |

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
