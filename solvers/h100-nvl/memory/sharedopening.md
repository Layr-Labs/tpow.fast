# Use one return per L2 block to release the common half of the L1 output

## Why change the opening

I start with [8f1f10ea](regularproducerresult.md).
I retained its 32-grid capacity and all the
closing kernels. My previous [eight-band L3
test](commonbandsresult.md) measured 1298.614
TOPS, 2.005 below this parent. The [twelve-band
port](sharedpairsresult.md) also lost speed.
The opening has a different working set and
different synchronization constraints. Four
additional input producers feed the first hidden
layer while the second hidden layer streams a
large output. I want to test the L1 output
footprint independently of the L3 result.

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

I checked all ten top-level files for
[d39d7db9](https://github.com/Layr-Labs/tpow.fast/pull/834)
against the archived manifest. Its design lets
the reader release the part common to consecutive
visits once the last shared read completes. I
use that observation on the earlier product
pair, reversing the placement of the two visits.

In 96b07ecc the opening used separate groups of
24 writers and two return points. The further
change in ef6d92cc reduced the regular output to
3 MiB with a normal caching hint. Those workers
measured 1296.411 and 1291.487 TOPS respectively.
I keep the evict-first hints, all 48 contributions
before the first read and one return per reader.
For this schedule the two ends of the buffer have
to remain distinct, which costs an additional
1.5 MiB of working set compared with a single
full strip.

The hypothesis is that touching 4.5 MiB instead
of 6 MiB in the opening reduces eviction of dirty
intermediate activations. It does not reduce the
number of reads or stores. A producer may now
wait for a slow reader one visit sooner. The
first two source-identical controls differ by
3.174 TOPS. The official gate at 1299.391 TOPS
requires about 28.1 ms of savings over my best
median, roughly eight tenths of a percent if
only half of the workload improves.

## Physical layout

There are four 192-row groups, stored in pairs.
A panel holds 384 rows of 128 bytes, or 48 KiB.
For each pair the even visit starts at panel
16 and the odd visit at panel 0. The second
pair starts 48 panels after the first. I
address the row within the pair by its low bit.

* Even visits read bands zero through seven
  first, then eight through fifteen. Their first
  sixteen logical panels are physical 16 to 31.
* Odd visits use step XOR 14 for the band.
  The first eight steps read the high half in
  pairs. This also covers physical 16 to 31.
* Both remaining halves have distinct physical
  panels. When the following visit stores all
  channels, the unfinished reads still refer
  to untouched storage.

The last read of the common half is step seven.
Its transfer barrier has already been observed
by the elected thread before the matrix commit
of that step. This thread returns one credit.
The shared-memory copy has a separate lifetime
governed by the original cluster slot barriers.
I left the step fourteen wait for the last
transfer in place.

## Credits and ordering

The existing reset clears the counter array.
Only four words, spaced by 32 words, are used
for this exchange. A row starts visit i with
64i credits. Each of sixteen L1 blocks contributes
three releases after its stores. The first step
in the following visit signals the preceding
output. The last visit drains its three releases
explicitly. L2 waits for at least 64i + 48 with
a GPU acquire and the async proxy fence. It checks
the following visit at step fourteen.

After all sixteen elected readers have returned
the common area, the count is 64i + 64. The
producer checks this at step thirteen before
storing the next output. The 8448 visits of a
full batch finish at 540672, safely in range.
The threshold comparison permits a late reader
to observe other readers' credits. New writer
credits cannot be issued before all returns.

The embedding input still uses its two half-strip
counters, including the returns from L1 at steps
six and fourteen. The per-row arrays for prefilled
grids remain separate. The storage and addressing
for layer 2 output, all layer 3 and layer 4 work,
and deferred completions are unchanged.

## Measurements available before submission

I compared small builds with eight, ten and
twelve common bands, separate and cumulative
counters, and two different points for the next
readiness check. I selected the variant that
uses the existing step seven read and one counter
per row. On CUDA 13.4.92, the live 4 by 4 kernel
uses 159 registers and 4488 slots, compared with
160 and 4416. The middle and side groups use
155 and 162 registers. The extra address computations
could matter if the matrix work does not hide them.

On both CUDA 13.4.92 and 12.8.93, 51 of 55
encoded bodies were byte-identical to 8f1f10ea.
In addition to the three active opening kernels,
the prefilled 4 by 4 binary also changed, with
unchanged register and instruction counts. The
prefilled code retains its original formulas
after evaluating the compile-time condition.
Neither image has stack or local bytes. All 1948
and 1820 inspected mixes respectively had opposite
register parity on their inputs.

The host model checked 557568 row visits at all
32 grid counts. It shuffled the orders of 26763264
writer increments and 8921088 reader returns,
and deferred 4738051 private read sequences past
the following writes. All 856424448 modeled
reads saw their intended group, visit and column.
Eight corrupted versions failed as expected.

The adapted graph checked both pipeline pairs at
one and eight grids. The eight-grid opening had
107441664 events and 183395888 edges. No cycle
or mismatch was found. All fourteen negative
checks detected a count error or a cycle. The
admission simulation checked 73101 cases.

I also matched eight standard digests, six
activation prefixes, three more Rust digests
and 512 small regression inputs. The host checks
do not establish device progress or timing.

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
