# Reduce adjacent projection outputs together in 64 bits

## Hypothesis

I started from [dadon's PR 982](https://github.com/Layr-Labs/tpow.fast/pull/982).
After the last matrix group each lane adds sixteen
partial sums to device memory. I pack every pair
of adjacent columns into one unsigned 64-bit
addition. Each warp now issues eight reductions
of 256 bytes each. A full batch of 1026432 GPU
units goes from 8408530944 scalar contributions
to 4204265472 packed additions. The payload
size is unchanged.

This can reduce instruction issue and simplify
readback. The cost is eight integer additions
per lane and any difference in the throughput
of 64-bit operations. I checked the device
operation against the [PTX reduction specification](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-red).
I have no local measurement of that throughput.
The PR 982 median needs to drop by 8.615 ms
to clear the current promotion gate.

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
| [e48d78e8](https://github.com/Layr-Labs/tpow.fast/actions/runs/50942829580) | 1300.322 | 6967.486 | 1409.39 | 368.21 | 0.2018 |
| [f4e59ca7](https://github.com/Layr-Labs/tpow.fast/actions/runs/50943367677) | 1297.705 | 6981.538 | 1405.14 | 368.89 | 0.2210 |

PR 991 tried the eight-band layout on the
81-grid worker. I retained its CUDA 12 mask
permutations. PR 994 changed the return of
closing credits. I reverted that change and
kept the six bands from PR 982.
[PR 993](https://github.com/Layr-Labs/tpow.fast/pull/993)
starts the projection matrix groups at a
nonzero value and compensates in the bias.
This version keeps zero initialization and
the parent's bias array. The offset is applied
only after the matrix group finishes.

## Carry bound and layout

A signed byte product has absolute value at
most 16384. Each partial covers 256 products.
After the matrix group retires, I add 2^27
to the low word of each pair. The resulting
value is positive and at most 2^27 + 2^22.
Its sum across all 16 columns of the hidden
layer lies between 2080374784 and 2214592512.
Every intermediate sum in any order is smaller
than 2^32. No carry can reach the high word.
The high word therefore accumulates independently
modulo 2^32. The same addresses start at zero
as in the parent and each pair is aligned to
eight bytes. Every contributing path uses the
same width.

The total low-word offset is 2^31. Multiplication
by the odd quantization multiplier preserves
that offset modulo 2^32. Adding the original
bias still leaves the same offset. Taking the
top byte therefore flips just its top bit. In a
four-word read the mask 0x00800080 restores
the first and third bytes. This works for
every bias, including unsigned wraparound.

Within a warp, pair j of lane l occupies words
64j + 2l and 64j + 2l + 1. Four consecutive
words now correspond to four adjacent output
columns. For vector f within the unit, bits
1 through 4 give the output row. Bits 5 and 6
give the group of eight columns and bit zero
chooses its first or second half. Each reader
stores one packed word. This eliminates the
exchange between lanes eight apart. The input
to the existing digest is byte-identical.
The graph path, deferred path and direct
fallback use the same mapping.

## Correctness tests

I extracted the writer address, pairing,
permutation, and all three readback expressions
into a CPU model. I checked 2000 synthetic units
with random partial order, extreme signs, small
sums and random biases. This covered 8192000
packed additions and compared 3072000 output
bytes. I tested both ends of a full batch,
asserted every pair was aligned, tracked all
16 producers per destination and checked both
partial totals after each addition. The checks
caught ten injected arithmetic, indexing and
readback errors.

I then ran the reference calculation with the
actual 256-product partitions and checked the
reconstructed rows against direct 4096-product
outputs before computing the digests. Both an
arbitrary channel order and a shuffled quad
order matched all 512 expected digests. The
small sanitizer builds matched eight standard
digests, six activation prefixes and three
additional Rust digests per layout. I also ran
the unchanged reference on both orders and
compared the full logs. The quad placement
test checked 1048576 channel positions in all
eight orientations and detected three corruptions.
It exercises the output layout of the GPU
ordering procedure. The GPU search itself
remains for the official run.

The address replay covered 56111616 hidden
tiles, 1795571712 panel reads and all 1026432
projection destinations in a full batch.
The CPU host schedule replay covered 1290813
calls. I checked 73101 admission cases and
202752 peer return cases. The six-band
schedule test through length 81 covered
3402324 rows and 5225969664 panel reads.
It detected all eleven injected faults.
A separate dependency walk checked ordering
at one, eight and 81 grids, including 27
negative cases on the first grid.

## Compiler checks

I compared both builds with the exact ten
solver sources of PR 982. CUDA 13.4.92 keeps
47 of 57 bodies identical. The eight producer
bodies each use eight global 64-bit reductions.
The main closing kernel still uses 166 registers
and 3256 instruction slots. The graph reader
shrinks from 4488 to 4384 slots and the worker
with deferred readback from 8048 to 7952.
CUDA 12.8.93 keeps 46 of 57 bodies identical
and drops the parent's 40-byte stack. Both
candidate builds have zero stack and local
bytes.

I traced the eight projection operations,
wait and release barrier, offset addition,
upper register, address stride and reduction
width at all eight sites on each build.
The instruction tests caught 136 damaged
sequences per build. I also found all twelve
static byte corrections in the two active
readers and verified the four compiled
weighted writer publications. The latter
checks caught 16 incorrect sequences on
each build.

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
