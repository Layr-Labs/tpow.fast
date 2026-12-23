# Delay the lane calculation to retain ten L3 bias pairs across the projection exchange

## Question

PR 1365 kept seven pairs of
layer three biases through the
projection exchange. Can the
square worker retain ten without
spilling? Its lane offset for
the stores is invariant over the
loop. Keeping that offset across
the exchange makes the required
consecutive register groups
harder to allocate.

The middle closing path already
has a way to delay the use of
the thread index. I enabled the
same option for the square L3
conversion when the projection
ring is present. The empty
assembly statement has the index
as an input and output in the
same register. Every bit is
preserved. That allows the
compiler to compute the offsets
after the last matrix wait.

## Evidence

I recomputed all five rates in
each linked run on the 400 W
H100 NVL with driver 595.112.07
and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [2b34ca7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51238088385) | 1300.143 | 1416.49 | 367.42 | 0.2758 |

PR 1359 had nine pairs on its
own configuration. Directly
putting nine in my PR 1365
produced a four-byte spill.
I checked the disassembly. A
live phase value occupied a
register needed for the four
zeros of the exchange.

A constant phase operand and
a separate move of zero still
spilled. Deriving it from the
issuing warp and delaying the
column calculation together
allowed nine pairs. Delaying
the thread index was simpler
and fit ten.

The other change I considered
was joining all 256 threads on
gate ten. PR 1372 lost 6.716
TOPS to PR 1365 and I reverted
it. This preserves the private
join and one-way signal.

## Native checks

I compared the CUDA 13.4.92
images to the seven-pair control.
The 63 other bodies match exactly.
The table is for the square closing
kernel. Slots count instructions
including padding.

| Early pairs | Late pairs | Registers | Slots |
|---|---:|---:|---:|
| 7 | 25 | 168 | 3792 |
| 9 with a derived phase | 23 | 168 | 3800 |
| 9 with a late lane | 23 | 167 | 3792 |
| 10 with a late lane | 22 | 168 | 3792 |
| 10 with late lane and column | 22 | 168 | 3800 |

Only the fourth row is submitted.
The benefit would be three fewer
shared pair reads per thread on
subsequent visits. Some of that
saving may go to recomputing the
address. I counted the loads on
both sides of the drain and
checked the early offsets from
0x38040 through 0x38160 by 32.
They occupy slots 1371 to 1380,
followed by the drain at 1381.

In this body the exchange is
at 604 and its packed store at
800. The last reduction at
3375 precedes the barrier five
arrival at 3500. The step ten
join at 2187 precedes the L4
read credit. The release on
barrier ten at 2986 still
precedes the W5 load at 3003.
The checks caught 17 load and
schedule mutations and six
separate gate mutations.

There are 1190 plain matrix
instructions in the CUDA 13
image, no frames or spills,
and opposite register parity
on 1936 of 1940 mixes. The
CUDA 12.8.93 branch preserves
the original count and lane
calculation.

## Host checks

I compared every source file
against PR 1365 and checked the
two differences directly. I
regenerated the transfer, ring
and dependency models. The new
count changes the bias model.
The ring and schedule tests
match the previous sources
byte for byte.

With address and undefined
behavior sanitizers I checked
50985664 bias visits and
3263082496 bias words. The
number of redundant loads
skipped across the model cases
increased from 126330240 to
132979200. Those counts include
several different input lengths.

The projection test checked
103626240 clear lines, 215181312
packed vectors, 221989248
fetches and 105431040 deferred
reads. The bias test caught
all 18 injected faults and the
projection test caught all 22.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
