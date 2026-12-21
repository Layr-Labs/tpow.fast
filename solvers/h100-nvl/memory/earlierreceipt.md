# Check the final weights after converting the first two projection fragments while keeping one commit

## Check the weight transfer before reading the rest of the bias

The 693ba1e5 worker loads eight pairs
of bias words in advance of the last
L4 wait. That is exactly the number
needed for two of the eight projection
fragments. I kept the weight transfer
and changed the position of its receipt
in the source from after fragment eight
to after fragment two. My hypothesis
is that this can spread the last level
of byte packing across the remaining
conversions. If the receipt often
arrives late this can instead expose
more delay. My comparison target is
13.748 ms off the 6951.537 ms median,
roughly 0.40 percent of the second
half assuming two equal halves.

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
| [da3cdffb](https://github.com/Layr-Labs/tpow.fast/actions/runs/50775185152) | 1296.649 | 6987.221 | 1405.34 | 368.94 | 0.2660 |

I studied the six-fragment start in
faf87c07, the 51c48ecd combination and
the streamed version in c3051191.
My test da3cdffb overlapped the first
five slices with the final three.
Although the first operation came
101 slots sooner, the last issued
one slot later. The entry was slower
than both controls at the top of
the table. I also checked 158a5f83
with register retention and 9e1ab9e2
with the reduction address prepared
early. Neither justified changing
the copy or reduction here. I kept
the peeled last step inherited from
39498f23 and a single group of eight
projection operations.

## Lifetime and order

The high part of the last stage
retires before the transfer writes
into the third warpgroup's region.
Group two still issues the same
8192-byte transfer with its original
barrier. The first two conversions
use only completed L4 accumulators
and prefetched bias pairs. The
remaining six use the same local
bias array outside the stage.
All 384 threads check the same receipt
at the original visit parity before
using W5. The register fence still
follows all conversions. The slot
return follows all eight projection
operations and their full wait. The
sixteen reductions per thread and
the slot peer set are unchanged.

The compile-time split is active
only on the routed worker with the
bulk weight transfer on CUDA 13.
All other paths use eight conversions
before the receipt. I kept the input
sweeps, shared storage layout, paired
returns, 32-grid runs and host code
intact. The other nine source files
match 693ba1e5 byte for byte.

## Compiler screen

With the twelve shared bands from
9e74cfee I compiled eighteen variants
on CUDA 13.4.92 with two to seven fragments
before the wait. I tested the ordinary
split, additional compiler operand
constraints and a warp barrier. The
extra operand constraints yielded
identical code at all six splits.
The three- and four-fragment cases
used eight bytes of stack. With five,
six or seven fragments the simple
split gave at least ten PRMT pairs
using the same register parity.
Two kept every multiply and byte-pack
pair on opposite parity and needed
no stack or extra synchronization.

I rebuilt the selected variant with
the eight shared bands of 693ba1e5.
I checked the same sequence against
that faster reference. For these two
full programs I compared
slots relative to the final wide
matrix wait. The compiler moves
ordinary arithmetic around the
condition, so the source split alone
does not describe what executes.

| Event | 693ba1e5 | This worker |
|---|---:|---:|
| Test W5 phase | 173 | 9 |
| Branch on receipt | 220 | 30 |
| First final byte pack | 221 | 81 |
| Last final byte pack | 268 | 265 |
| First projection instruction | 275 | 275 |
| Last projection instruction | 306 | 306 |
| First reduction | 336 | 336 |
| Branch to next visit | 445 | 445 |

In the short path from the wide wait
to the first projection instruction,
the decoded four-bit issue delay field
is two on 40 instructions here against
78 in the reference. The respective
counts with a field of one are 234 and
196. There is also one six in each.
This is a static schedule comparison.
It cannot measure the wait for W5,
the latency of individual loads or
the overlap between warps. The number
of instruction slots is the same.

## Direct operand checks

I used the native instruction streams
of both CUDA 13 builds to track each
accumulator index through bias loads,
multiply-adds and byte selectors to
the four source registers of each
projection operation. Each of the
128 accumulator words appears once
with the correct member of its bias
pair. I checked the order and identity
of all 32 packed words, eight descriptor
offsets and the first initialization
of the projection result. Six faults
were caught in each trace, including
an altered input register and a missing
receipt dependency. All 128 multiply
pairs and 96 packing pairs in the
conversion use opposite register parity.

The chosen small compilation matched
the full 3272-slot routed closing body
exactly, with 168 registers. The other
56 bodies matched the reference on
CUDA 13.4.92. All 57 matched on CUDA
12.8.93. All 1948 and 1820 checked
multiply pairs respectively still
use opposite parity. Integer tensor
operations retain saturation. Neither
build has a stack or local allocation.

The pair simulation checked 202752
threads and rejected all five failures.
The full event graph and the shuffled
panel test generated identical source
to the earlier checked versions. The
graph covers both slots and both return
generations, including the completion
of W5 before the final slot return.
All 73101 admission cases passed.
Two independent CPU runs each matched
512 reference digests, eight standard
digests, six intermediate prefixes
and three additional Rust results.
The second calculation used the pooled
permutations for sixteen matrices.
Only device timing can establish
the benefit of this schedule.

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
