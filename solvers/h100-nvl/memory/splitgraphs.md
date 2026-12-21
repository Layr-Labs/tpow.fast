# Replay the two halves of a deferred bundle around the completion event

## Preserve the host completion between two CUDA graphs

The 32-grid worker can do the final
conversion of one bundle at the front
of the next. The existing full graph is
not used when either of those choices is
active. The direct path dispatches the two
concurrent triples through the runtime.
The main stream has to join two side
streams, copy the previous admission word
when needed and record its event before
starting the closing triple.

I read [dadon's PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880)
against [PR 864](https://github.com/Layr-Labs/tpow.fast/pull/864).
It separates a captured opening from a
captured closing at exactly that event.
I used this idea with my regular L3
specialization in [8f1f10ea](regularproducerresult.md).
I left the order of the original captures
unchanged and put the new ones last.
On admission recovery I explicitly clear
the new eligibility flag too. I keep the
host event outside the captured work,
so the host can start draining the old
output while the new closing stage runs.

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

I matched the published sources and archive
of the last entry. I also checked
[vitsalis's PR 885](https://github.com/Layr-Labs/tpow.fast/pull/885)
at 1300.212 TOPS, 1410.61 MHz and 367.76 W.
It modifies several kernels. Here none of
the existing encoded device bodies changes.
The [new channel ordering](pooledrowsresult.md)
from PR 880 measured 1296.643 TOPS in its
own run. I restored the previous order for
this experiment. I also restored the
original independent allocations after
[testing relative addresses](pairpitchresult.md).

## Expected effect

One direct opening and one direct closing
each enqueue a clear, a launch dependency
between three streams, the three kernels
and their joins. Capturing that sequence
replaces more than twenty calls with two
graph launches and an optional event. These
are coarse bundles of 405504 units. Much of
the dispatch can already run while the
previous work is executing. I expect at
most a fraction of a millisecond from the
calls alone across a typical full trial,
less than 0.1 TOPS. A larger gain would
need shorter delays between the staggered
starts or a reduction in time spent waiting
for blocks of the same cluster. The cost of
the first replay on a fresh process could
erase either advantage.

I specifically avoided moving the previous
completion event to the end of the second
graph. There a single host wait could
charge almost the entire closing time to
an output that was already ready. I also
kept the copy of the previous status before
the record and the copy of the new status
after the new closing triple.

## Replay states

There are two input slots. Each slot has
two front graphs and two back graphs. All
pointers are the ones already allocated
before capture. The parameters for the
next bundle still move through the input
slot in stream order.

* The front has 8448 visits on the regular
  groups. Its first clear covers 135168
  synchronization words and two admission
  words. Its mode chooses either the empty
  descriptor or the digest descriptor for
  the opposite buffer.
* With a previous output the graph copies
  one 32-bit word to index two of the
  opposite host status. The host then
  records the completion on that stream.
* The back has 8194 visits on the regular
  groups. Its clear ends before the two
  admission words so the opening result
  survives. Both words are copied into
  positions zero and one of this buffer.
* If the current output cannot be deferred,
  the final kernel covers 3168 blocks of
  128 units each. A full grid has 12672
  units, and 32 of them pad to 405504
  exactly. The same partial array is reused
  only after the previous opening has
  joined all readers.

Each of the eight captures has its own
executable. If one fails, any preceding
new captures are destroyed and the
existing direct path stays available.
An error during replay is returned to the
caller without launching a second copy
of a partly executed bundle. The direct
path still handles the pre-tail event and
partial sizes. If the device reports that
one of the triples did not achieve full
admission, the original recovery drains
the stream, disables all pipeline replay
and rebuilds the two outstanding slots
with their original inputs. Emission order
and the CPU suffix policy are untouched.

## Checks

I copied the new graph construction, launch,
destruction and dispatch bodies into a
host checker that records a sequence of
typed commands instead of calling CUDA.
I compared to the operations extracted
from the ordinary full-bundle path. The
checker records the buffer, both grid
counts, which predecessor is requested,
the offsets and lengths of both status
copies, the destination of the completion
event and the final launch dimensions.

There were 1664 combinations of capture
state, slot, both completion flags, the
pre-tail flag, pipeline availability and
four sizes. The sizes were one unit, one
grid, one short of a full batch and a full
batch. Only 18 combinations used both new
graphs. Ineligible cases were checked for
dispatch back to the existing path. I
tested errors at all eleven capture
positions, including the two previous full
graphs and the initial short one. I
destroyed the entire set twice and checked
that the count of live handles returned to
zero. Injecting a failure at either launch
on each eligible combination gave 36 error
paths. All stopped at the failing call.
Four deliberately incorrect recordings
were detected. I enabled undefined behavior
and bounds checks for this test.

The mock checks command ordering and cleanup.
Only a real GPU run can check capture,
co-residency and replay latency. I also
ran 73101 admission cases and compared
eight standard digests, six intermediate
prefixes, three independent Rust outputs
and 512 reference digests on the CPU.

All 55 kernels from 8f1f10ea matched byte
for byte on CUDA 13.4.92 and 12.8.93. Both
images have zero stack and local bytes.
The checks covered all 1948 register pairs
on the newer compiler and 1820 on the
other build. All retained distinct source
parity. The instruction counts and the
existing waits, barriers, transfers and
accumulator operations are unchanged.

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
