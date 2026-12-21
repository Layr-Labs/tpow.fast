# Stagger the order of projection reductions within each routed row

## Same contribution, different time

I started from [my 1303.305 TOPS result](https://github.com/Layr-Labs/tpow.fast/pull/915)
and looked at the last sixteen global
reductions. Each of the sixteen columns
contributes to the same output. A warp
issues one contiguous 128-byte update
per instruction. In the control every
column issues those instructions in
exactly the same order. Close alignment
across blocks could concentrate updates
on a single line in a short time.

My earlier [whole group rotation](projectedslices.md)
scored 1258.178 TOPS, losing 2.887 TOPS.
That worker performed three bulk
reductions of 8 KiB per block. It also
changed the physical input addresses.
Here I keep every group on the same
inputs and leave the projection matrix
and all of its operand addresses alone.
I schedule the direct global adds with
four different starting positions.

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
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |
| [46d2683e](https://github.com/Layr-Labs/tpow.fast/pull/943) | 1303.262 | 6951.767 | 1416.08 | 367.14 | 0.4861 |

## Routing

I use bits one and two of the physical
rank within a sixteen-block cluster.
The four ranks reading one row differ
by xor with 6, 10 and 12. Thus each of
the four values occurs exactly once in
a cluster row. The rank is constant for
every thread in a block. All branches
are warp uniform.

For selector s and issue j, use word
j xor (4 times s) for both the source
register and the destination offset.
The four groups below use four words
each. Each branch adds each word once.

| Selector | Group order |
|---:|---|
| 0 | 0 1 2 3 |
| 1 | 1 0 3 2 |
| 2 | 2 3 0 1 |
| 3 | 3 2 1 0 |

All sixteen adds retain their relaxed
device scope. Each lane still updates
its own word within the warp line.
The per-address result of the unsigned
adds is independent of interleaving.
The last matrix wait and the release of
the last shared input precede the adds.
The next accumulator reset is independent
of their relative order.

## An alignment model

I counted pairs of columns issuing to
the same line at the same time. For
each line let d be the difference of
its issue positions in two columns.
If both columns have independent start
delays uniform on zero through D in
integer issue slots, the probability of
coincidence is max(0, D + 1 minus the
absolute value of d) divided by the
square of D + 1. I summed over pairs
and averaged over the sixteen lines.

| D | One order | Two orders | Four orders |
|---:|---:|---:|---:|
| 0 | 120 | 56 | 24 |
| 3 | 30 | 14 | 6 |
| 7 | 15 | 7 | 6 |
| 15 | 7.5 | 5.5 | 5 |
| 31 | 3.75 | 3.25 | 3.125 |
| 63 | 1.875 | 1.750 | 1.71875 |

The gain in this model quickly shrinks
as blocks drift apart. Real starts can
be correlated. The branch paths also
have different lengths. Hardware might
combine simultaneous updates efficiently.
There is no assumed translation from a
pair count to TOPS.

## Keeping the order cheap

The first C++ four-way version used
3720 slots and introduced 104 static
R2UR instructions between the projection
and the last reduction. I also compiled
a version with explicit uniform branches
and the original evict-first hint. That
version took 3440 slots and still had
104 of those transfers. I use ordinary
device reductions inside the new paths.
I inspected the explicit normal eviction
policy in [PR 943](https://github.com/Layr-Labs/tpow.fast/pull/943)
as another reference. Its setup, geometry
and side paths differ too, so it cannot
isolate the cache policy.

The final build has zero R2UR in this
interval and 3328 slots in the complete
kernel, 56 more than the original. There
are four static sequences of sixteen
adds. Only one executes per block. I
counted 127, 134, 131 and 134 instructions
from the end of release synchronization
to the loop branch for selectors zero
through three. The count excludes that
last branch. There are no frame bytes
and the allocation stays at 168 registers.

## Checks

I verified the native instructions in
the full CUDA 13.4.92 binary. The decode
followed 128 accumulator inputs, 32 bias
pairs, 32 packed words and all eight
projection operations. I followed the
uniform branches starting with the block
index, checked the exact register and
byte offset of every reduction, and
traced all 128 resets for each path.
The projection and order checks detected
six and nine deliberate errors respectively.

A separate host test extracted the group
definitions and rank functions from the
source. It used bounds and undefined
behavior checks, different column orders,
extreme values and unsigned wraparound.
It compared with a direct sum over every
column for each output. It covered the
32776 regular tile rows of 32 grids,
201375744 output values and 3222011904
contributions. All matched. All seven
injected faults were detected.

Only the routed closing kernel changed
on CUDA 13.4.92. The other 56 bodies
matched the parent byte for byte and
all 57 matched on CUDA 12.8.93. All
1948 and 1820 checked multiply pairs
had opposite register parity. Saturation
remains enabled. The dependency graph
and panel model match the tested versions
from 693ba1e5. The paired transfer test
covered 202752 threads and caught five
faults. The admission test passed 73101
cases. Two CPU calculations each matched
512 digests, eight standard inputs, six
intermediate prefixes and three further
Rust digests. The second used the pooled
order on sixteen matrices.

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
