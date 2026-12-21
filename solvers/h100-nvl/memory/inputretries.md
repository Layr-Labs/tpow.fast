# Back off only after failed live input checks

## When the two consumers are still using a slot

The four live embedding blocks make three
new tiles per main visit. The third group
of a block fills one slot at a time in
an eight-slot queue. It writes one half of
the source for its own block and for its
peer. Both of their computing groups keep
the source until the second sweep ends.
When a slot is still in use, retries by 128
threads can compete with the other groups
for issue bandwidth. There is also a wait
for global space in the output path.

I isolated the two retry intervals I found in
[0xChqrles's PR 829](https://github.com/Layr-Labs/tpow.fast/pull/829)
on my [regular L3 worker](regularproducerresult.md).
I kept the local wait of the prefilled
path completely unchanged. Only the live
eight-slot producer asks for a 64 ns delay
on a miss. I also changed the live writer's
retry interval on its global return count
from 256 to 512 ns. Both retain an immediate
first attempt. The intervals are instruction
operands. They do not measure the actual
time before the next retry.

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

PR 829 reached 1297.481 TOPS with both
delays, the writer fences, graph changes
and different completion work. The later
[PR 858](https://github.com/Layr-Labs/tpow.fast/pull/858)
restored both original wait intervals on
a different memory layout and reached
1297.471. The similarity of these two
scores cannot tell us whether the delays
help. I kept all input preparation, graph,
memory layout, arithmetic and completion
work in the direct control.

The [single waiting thread](oneproducerresult.md)
previously measured 1298.194 TOPS. That
included an additional 128-thread barrier.
This time all producer threads still
observe the slot individually. I kept the
original GPU acquire on every global read
after the [earlier counter experiment](counteracquireresult.md)
at 1298.135 TOPS. The [writer fence](inputpublicationresult.md)
measured 1297.606 TOPS. This comparison
retains the input proxy fence on the readers.

Each of the four blocks produces 25344
source tiles in a 32-grid bundle. Its
first eight tiles need no wait for space
in the shared queue. That leaves 25336
opportunities for the new delay per
producer thread. Just one exposed 64 ns
delay in each of these would be about
1.62 ms per bundle. If the attempts usually
succeed or the producer is well ahead
of the readers, the delay can be hidden.
If the third group falls behind, the
readers will wait for data. A reduction
in energy would have to offset any net
increase in critical time. Reaching 50
basis points over 1299.391 requires about
28.1 ms saved on 8f1f10ea. These two
published controls with identical solver
sources differ by about 17 ms.

## The two tests

Before writing step s with s at least
eight, the producer tests slot s modulo
eight against the parity of the previous
use, the low bit of the quotient of s
minus eight by eight. The expected arrivals
are still the two consumers of the slot.
A hit on the first attempt branches over
both the delay and the repeat instruction.
A miss requests a delay before another
check of the same word and parity. A miss
there branches back to the delay.

The other check executes in the first
thread after each pair of physical halves
has been used once. On the first tile of
a new half it loads the return count for
the same physical half two generations
back. Exactly 32 readers return once
each. Equality branches to the join. A
failed test leads to the new 512 ns
request before the same acquire load.
All 256 computing threads still meet at
barrier five before using the free space.

I retained the earlier positions of the
source stores, remote writes and arrivals
for each slot. Deferred output work is
after those operations. The two sweeps
through three input tiles, channel order
on odd turns and output addresses are
unchanged. All main, middle and closing
kernels match the parent in both images.

## Independent tests

I parsed the branches, labels and wait
operations from both inline assembly
sequences into CPU control flow and
extracted the slot and parity arithmetic.
I also extracted the global credit loop
and its join. I checked the first eight
slots, every wrap through 32 grids and
all earlier grid counts. In separate
cases I checked the prefilled policy
with two, four and eight slots. For each
test I checked the address, parity, count
of polls and position of every sleep.
I varied the number of failed attempts
from zero through 36 on the slot and zero
through 17 on the global counter.

| Event | Count |
|---|---:|
| Initial uses without a previous owner | 2816 |
| Reused slots checked | 6688000 |
| Shared checks including retries | 127071636 |
| Global waits for a new half | 1114880 |
| Participants in those joins | 285409280 |
| Delay instructions modeled | 39578239 |

Six negative cases flipped the parity,
changed the slot, changed or skipped a
delay, changed the credit pointer or
omitted a join participant. All six
failed. The dependency graph extracted
from the new source matches the original.
The control graph for one, eight and
32 grids had no mismatches or cycles.
The 32-grid opening had 429361152 events
and 734129392 edges. Those events model
eventual successful waits. The loop
tests cover the retries separately.
The tests cannot predict scheduling
delays on the device.

## Inspect the actual instructions

The changed online side function retains
162 registers, 8064 slots on CUDA 13.4.92
and 8544 slots on CUDA 12.8.93. All other
54 functions match byte for byte on each
compiler. In both builds I located the
global 512 ns delay at slot 437 between
two strong GPU loads. Both checks compare
with 32. The hit skips over the retry.

In CUDA 13 the two local phase checks are
at 969 and 972 and the new 64 ns request
at 971. The branch at 970 skips over the
second check on success. A miss at 972
returns to 971. All these positions are
two slots later on CUDA 12. Both checks
use identical addresses and parity registers.
There were no stack, spill or local bytes.
I checked 1948 and 1820 mixes respectively
for distinct source register parity.

The separate launch tests covered 73101
admission scenarios. I checked eight
standard digests, six activation prefixes,
three additional Rust digests and 512 small
regression inputs.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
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
