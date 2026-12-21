# Load two accumulator reset words with each remaining bias pair in the first three routed layers

## Hypothesis

Each visit starts 128 accumulators per
thread at the same nonzero offset. The
first three layers convert those values
using pairs of channel biases. Ten pairs
are already available when the last
tensor instructions retire. The remaining
22 pairs cost 22 two-word loads. Could a
four-word load put the unused two words
straight into next visit's registers?

The previous worker had four-word reads
of one repeated address. The compiler
combined identical reads and then used
moves to fan the values out again. I now
couple a different bias to each of the
desired accumulator pairs, giving the
compiler a reason to keep the separate
reads. A savings of 44 warp instructions
per group of 128 conversions could remove
around 132 issue cycles per block at four
warp schedulers over twelve warps. This
is a throughput hypothesis. The wider
shared loads may increase pressure on
the load and store units.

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
| [28d67730](https://github.com/Layr-Labs/tpow.fast/actions/runs/50816803803) | 1299.660 | 6971.038 | 1409.59 | 368.27 | 0.4330 |

## Placement

I started from 693ba1e5 and changed the
4 by 4 routed grids in CUDA 13. The first
three layers have fixed columns on this
path. Each block needs one 1 KiB bias
table throughout the kernel. The second
bank exists for rotating supplemental
columns, which use other kernels. I use
both banks in these fixed-column blocks.

The first 128 threads each read two
consecutive bias words and store them
alongside two copies of the normal
offset. The 2 KiB table occupies
0x38040 through 0x3883f, wholly below
the head barrier and the reset vector.
The ordinary shared stores are before
the existing cluster arrival and wait,
which provide release and acquire
semantics for this data under the
[NVIDIA PTX memory model](https://docs.nvidia.com/cuda/parallel-thread-execution/).
The step-two transaction drops the
bias transfer and reduces its byte
expectation by exactly 1024 on the
first visit. All the X and W requests
stay where they were. The fourth layer
and moving-column workers retain the
previous bias handling.

The next accumulator receives two
offsets from each bias pair with
index p from 10 through 31. The targets
are words 4 times (p minus 9) plus 2
and 3. Their current values have already
been used. The existing resets cover
the other 84 words. The new loads place
all 44 values directly at their next
tensor instruction's register locations.
Bias order, the alternating bank layout,
quantization, saturation and the two
output stores per conversion group all
stay the same.

## Search and compiled result

I compared partial and complete pair
coverage, both word orders and different
distances from the last read. A gap of
one with all pairs increased stack use
by 88 bytes. With explicit memory
dependencies a gap of six still spilled
eight bytes. Gaps of seven, nine and ten
did not spill. I used nine based on the
two conversion lengths and the direct
placement of all 44 offsets. In the
closing grid I tested distances from
seven through ten. All four builds used
168 registers and 3232 instruction slots.

The table counts through the first
loop branch after the conversion,
beginning at the final group wait.
I read the machine code of the complete
CUDA 13.4.92 builds.

| Region | Before | After |
|---|---:|---:|
| First opening conversion | 400 | 355 |
| Second opening conversion | 404 | 358 |
| Third layer conversion | 403 | 359 |
| Complete opening kernel | 4400 | 4440 |
| Complete closing kernel | 3272 | 3232 |
| Opening registers | 159 | 163 |
| Closing registers | 168 | 168 |

The startup and compiler's layout of
the opening loop cost code space.
The two complete kernels together
have the same size. I also compiled
the change in the opening pair alone.
That build preserved all other kernels.
The three-layer version preserves the
other 55 of 57 bodies. CUDA 12.8.93
preserves all 57. Both builds have
zero stack and local storage. All 1174
and 870 integer tensor instructions
retain saturation and all 1948 and
1820 inspected multiply pairs read
opposite register banks.

## Fourth-layer attempts

I tried the same idea in the fourth
layer with full coverage, alternating
pairs, and selected intervals. Sixteen
variations all used stack space. Eight
of them also triggered a C7512 warning
about serialization. The other eight
used 16 to 24 bytes of stack. I kept
that layer on the original schedule.

## Checks

A native instruction interpreter
tracked all 128 inputs, 32 bias pairs,
96 byte permutations, eight output
vectors and 128 new accumulator values
in each conversion. It checked the
positions of every packed byte against
the previous worker. It rejected nine
faults per conversion. I checked the
projection separately through all
eight tensor operations and six faults.

An independent host test extracted
the startup code and conversion
expressions. It ran with bounds and
undefined behavior checks on 16
shuffled assignments, including all
384 threads. It checked 251658240
conversion bytes, the same number of
resets and 21626880 combined loads,
including the old path as a control.
For 327680 requests the 2560 omitted
transfers removed 2621440 expected
bytes. Fourteen negative tests passed.

The independent panel and dependency
models still match the parent. I checked
202752 paired-thread cases, five negative
tests and 73101 admission schedules.
Two independent host calculations each
matched 512 reference digests, eight
standard inputs, six prefixes and three
additional Rust results. The second pass
used the sixteen reordered matrices.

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
