# Spread four groups of projection additions using relative word offsets

## Hypothesis

Sixteen blocks supply partial products for
the same output. When they retire together,
the first group of stores can all target the
same lines. I want to test distributing the
first requests across four disjoint groups
without inserting a path selection branch.
If that saves 75 exposed cycles per closing
tile, 87 thousand tiles per SM at 1.3 GHz
would save about five milliseconds. PR 982
would need about 8.6 ms overall to clear the
promotion threshold. The change could also
cost time if the reductions already overlap
the following visit or if pointer arithmetic
delays the projection.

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
| [0dd4bf43](https://github.com/Layr-Labs/tpow.fast/actions/runs/50916779784) | 1296.383 | 6988.655 | 1401.08 | 369.18 | 0.2755 |
| [aaec7cd8](https://github.com/Layr-Labs/tpow.fast/actions/runs/50855911384) | 1297.881 | 6980.593 | 1413.85 | 368.49 | 0.3920 |
| [e5603ba6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50962562364) | 1300.884 | 6964.479 | 1408.99 | 367.88 | 0.4948 |

I used dadon’s 81-grid [PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982)
plus the CUDA 12 mask fallback from
[PR 991](onlineeightresult.md) as the base.
I checked the weights and reduction addresses in
[PR 1021](https://github.com/Layr-Labs/tpow.fast/pull/1021)
against its archived files. That run changed
many things together, including using eight
permutations for the projection. My own
[earlier experiment](ordergroupsresult.md)
kept the weights fixed and selected one of
four orders with branches. Here I use one
instruction sequence with four relative
offsets. Each group still traverses its four
registers in increasing order.

## Exact channel mapping

For a 256-channel input strip s I pack output
column n at the slot n XOR ((s AND 3) << 3).
This swaps groups of eight output channels.
The low three bits, input swizzle, activation
permutation and address within a group are
unchanged. Only the optimized projection with
global reductions uses this layout.

For register i in 0 through 15, let g be i
divided by four, rounded down. The projection
now computes the contribution for output group
g XOR (s AND 3). The corresponding address in
32-bit words relative to the output buffer is

    tile_row * 6144 + warp * 512 + lane
    + 128 * (g XOR (s AND 3)) + 32 * (i AND 3)

The first three terms have bits 5 through 8
clear, so the source can use OR to insert the
group bits. The base pointer is added after
this operation. Its low bits need no assumption
beyond natural word alignment. The layout fits
in 32 bits for all 81 grids. For the main
CUDA 12 specialization the low bits come
directly from the cluster column. I checked
the routing and the supplemental expression
over 448 cases. Sixteen disjoint slices of
256 signed products each still contribute to
each result. The absolute bound is 67108864,
and unsigned additions preserve the final
32-bit representation including negative sums.

## Scheduling

I compared five placements of the 128 offset
writes. For perspective I also checked the
80-early result in [my prior run](earlierresetsresult.md).
I summed the encoded stall counts, charging
at least one per instruction, from the final
hidden wait up to the last projection issue
or the first loop branch after the reductions.
These static sums omit hardware dependencies
and cannot predict the measured time.

| Early in source | Last issue | Branch |
|---:|---:|---:|
| 16 | 441 | 697 |
| 32 | 448 | 683 |
| 48 | 460 | 673 |
| 64 | 468 | 660 |
| 80 | 479 | 650 |
| Original PR 982 | 430 | 665 |

I selected 48 as a compromise. In source the
first loop covers positions 80 through 127.
With each reduction i the other loop covers
position i and four more starting at 16+4i.
Together the two loops set every offset once.
The CUDA 13 build schedules 25 of those writes
before the first projection issue and 48 before
the wait. On CUDA 12 the counts are 32 and 48.

## Verification

I extracted the packer and reduction indexing
from the candidate. A CPU check compared them
with an independent signed 64-bit dot product.
I used four output base offsets, shuffled
channels, two random cases and both extreme
products involving -128. The check covered
100663296 terms, 393216 partials and 24576
totals and caught nine injected mistakes under
bounds and undefined behavior checks.

I built all 57 kernels on CUDA 13.4.92 and
12.8.93. There was no stack use or spilling.
On 13.4 the primary closing kernel went from
3256 to 3264 slots and from 166 to 168
registers. The packer went from 48 to 56
slots. 48 kernel bodies were byte identical
to PR 982 on that compiler.

In both primary closing disassemblies I
verified the 128 distinct writes to R24
through R151 and the 16 reductions with
four base registers and four byte offsets.
Dropping any of those 144 instructions failed
the check on each build. A separate CUDA 13
trace checked the path from the bias loads
through the projection inputs and caught all
264 injected changes. The publication check
covered four sites on each build and caught
16 errors on each.

The schedules, admission checks and addresses
outside the projection match the tested
six-band control. I compared the generated
tests to that control. I updated the arithmetic
reference to account for the new physical
projection positions.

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
