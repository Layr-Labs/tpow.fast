# Keep both halves of the projection weights in registers and publish each from its own retired slice

## Reuse a stationary column until the end of the grid

Each primary L4 block projects 256 input
channels onto 32 outputs using the same 8 KiB
of W5 on every visit. In the 1302.441 TOPS
9e74cfee worker the third warpgroup issues a
bulk transfer for each visit and the projection
waits for that receipt. The final step has two
commits. The first retires the region that the
transfer will overwrite. The second can run
at the same time as the copy.

I kept the split. Groups zero and two load
a half each once, then publish their halves
into their own retired storage while the
second commit is outstanding. The new path
applies to the routed 4 by 4 closing worker
on CUDA 13 with the existing projection and
global reductions enabled. The changing
columns of the supplemental path still use
the original code.

With 64 primary consumers and 8194 visits,
the old requests total 4296015872 bytes
per full bundle. The new loads total 786432
bytes including a redundant 4096 bytes per
block to keep the prologue uniform. These
are requested bytes. The share served from
each level of cache is unmeasured. To clear
the current threshold I need about 18.362 ms
per measured trial, roughly 0.53 percent of
the closing half if the two halves cost the
same. The question is whether eliminating
the repeated request is worth the shared
stores, two local arrivals and longer
register lifetimes.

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
| [158a5f83](https://github.com/Layr-Labs/tpow.fast/actions/runs/50754660715) | 1290.793 | 7018.922 | 1411.22 | 370.14 | 0.1411 |

PR 915 changed only the Y3 geometry,
cutting the median by 4.614 ms from
9e74cfee. Its fastest call reached
1307.134 TOPS. That result arrived
after this variant was built. I kept
twelve shared bands here to isolate
the projection, and started checking
the eight-band combination separately.

My earlier test on d8afc2b6 in the last
row kept the two halves in groups zero
and one. It waited for all eight operations
to finish and used a 384-thread barrier.
It lost 42.322 ms relative to its own
control. This time I kept the original
final split from the 39498f23 lineage and
the existing asynchronous receipt, and
publish both halves before the final
wait. Group one is the existing staggered
group. Its progress is independent of
either publication once group two has
signaled the stagger.

I compared the prior 78c996c2 implementation
on 6afb50d7, the 0aab7496 bulk reduction
experiment and the 729d622d and 64eb349d
copy paths. Keeping the full slice in
group two takes sixteen words per thread.
All ten such probes on the current routed
worker spilled, with stack frames ranging
from 48 to 88 bytes. I ruled them out.

## Physical layout

Each column has 512 consecutive 16-byte
vectors. In the prologue, thread t in
group g reads vector

    256 * (g >> 1) + 128 * j + (t & 127)

relative to the column, for j equal to
zero and one. The second group duplicates
the first half once but publishes nothing.
Each publisher writes both vectors at
offsets relative to the upper panel of
stage one given by

    8192 * g + 2048 * j + 16 * (t & 127)

Group zero thus writes bytes 0 through
4095. Group two writes 16384 through
20479. Each interval lies inside its
own 8192-byte activation region. Both
end before the weights at 24576. The
first four projection slices address
the first region and the last four
use the second region. The distance in
descriptor units is now 1024. Both bases
are aligned to the same 1024-byte swizzle
period. W5 packing and the virtual channel
order stay the same.

At step fifteen both publishers issue
the original upper and lower commits.
Group two first waits down to two and
returns step fourteen. Each publisher
then waits down to one and synchronizes
its 128 threads. The remaining commit
uses the lower panel. It cannot consume
the bytes being replaced. The two vector
stores precede a shared async proxy fence.
Each group uses its own 128-thread barrier
again and sends a single arrival from
its first thread. The receipt is initialized
with count two. Every group still waits
for the last matrix result and for the
receipt with parity equal to the low bit
of the visit before reading both halves.
The final slot return follows completion
of the eight projection operations. Reuse
of the same slot requires the returns
from all three groups.

## Register and instruction checks

I compared ten split designs. Four early
bias pairs incurred eight bytes of stack
and eight pairs incurred 32. Both zero
and two pairs compiled without spills.
I kept two pairs and two arrivals. Eight
warp arrivals or skipping the redundant
prologue load in a branch cost additional
instruction slots. The remaining thirty
pairs are read at conversion with the same
source, bank swap and per-channel bias.

The two full builds used CUDA 13.4.92
and 12.8.93. On CUDA 13 the only changed
body uses 168 registers and 3296 slots
against 168 and 3272. The two LDG.E.128
instructions are in slots 1913 and 1915.
The loop back edge in slot 3123 targets
slot 2086, after those loads. In slots
2656 through 2671 I checked the wait at
one, the local barrier, two STS.128 stores,
the proxy fence, the second local barrier,
the arrival and the wait at zero. The
receipt check precedes all eight
IGMMA.64x32x32 operations. All 57 bodies
on CUDA 12 were byte identical to the
reference. Neither build has stack or
local allocation. Integer tensor operations
retain saturation and all 1948 and 1820
checked multiply-add pairs respectively
use opposite register parity.

## Independent tests

A host model used the actual W5 packing,
load and store expressions and both forms
of the matrix descriptor. It checked the
source index of all 131072 bytes through
393216 reads across three groups. It
shuffled warp completions, arrivals and
reader order across 8194 visits on each
of 64 primary blocks, covering 1048832
publications and 1573248 group completions.
Bounds and undefined behavior checks
passed. Eight damaged cases failed.

I added the two publisher dependencies
to the full scheduling model and tested
one, eight and 32 grids. The largest
closing graph had 416521472 events and
729381594 edges. The opening graph had
429361152 events and 734129392 edges.
Both were acyclic with matching counts.
All sixteen damaged graphs were detected.
The paired return check covered 202752
threads and five negative controls. The
regular overlap model generated the same
test as the reference. All 73101 admission
cases passed. Both host calculations
matched 512 reference digests, eight
standard digests, six intermediate prefixes
and three additional Rust results. One
used pooled permutations on sixteen
matrices. Device conformance and timed
audits remain necessary.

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
