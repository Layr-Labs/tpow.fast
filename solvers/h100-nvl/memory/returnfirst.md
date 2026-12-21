# Return the current source before acquiring the next one in the fourth layer

## What blocked the last transfer?

I started from [my regular L3 worker](regularproducerresult.md).
Its L4 lane requests the data for step fourteen,
commits the work for thirteen and reads the
publication count for the following visit. A
miss there postpones the return of shared slot
one and the copy for step fifteen, even though
the current visit's data has already been
published. The final request is on the path to
the projection, and other groups can run out
of work while the issuer waits.

I moved this poll for regular and supplemental
L4 to after the final transfer has been issued,
observed and returned to the producer. This
is the only change. Each visit still reads one
of two complete output slots. I use the control
counters, cache hints, 32-grid batches, bias
banks, step order and regular pair loop. The
first transfer of the next visit stays ahead
of the final multiply of this visit.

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

In [9f79b987](https://github.com/Layr-Labs/tpow.fast/pull/840),
zereraz changed the order of those two operations
to allow L3 to take work from L4. I checked the
source of that worker and adopted just the late
poll. My test uses the same visit numbers as the
control, allowing a single common address for
the return and for locating the following
publication. The previous offload measured
1269.935 TOPS. I have kept the assignment of
every tile and every bias in the direct control.

The three earlier timing variations give reasons
to measure on the actual device.

* An [early threshold](fourteenfirstresult.md) made
  some of the first L4 reads possible before the
  whole strip was visible. That change reached
  1298.248 TOPS. I keep all 48 contributions as
  a single requirement here.
* Moving the [producer wait](fifthstepreturnresult.md)
  to step five gave 1297.103 TOPS. It is back
  in step thirteen here.
* My earlier change delaying TMA requests on
  alternate steps measured 1253.980 TOPS. I
  retained every original issue point for the
  current test. The potential gain comes from
  removing an external dependency ahead of
  the final transfer.

The [twelve-band worker](twelvebandsresult.md)
measured 1298.386 TOPS. I reverted its common
buffer, cumulative counters, writer interlock
and early return. Here the regular reader
checks the entire final transfer before granting
permission to write over any of its source.

A poll that hits immediately is unlikely to
justify a change. The later poll can also
leave less time to overlap a miss with the
matrix instructions. I would need to save
about 28.1 ms in the full 8f1f10ea median
to reach 50 basis points over 1299.391 TOPS.
The two identical controls differ by about
17 ms without a solver change.

## Ordering

After the step fourteen commit the elected
thread waits for the completion of stage one,
phase one. This covers the transfer for step
fifteen. The other threads check readiness
at step fifteen. The elected thread's earlier
check is essential because it does not repeat
that check at the start of step fifteen.

For regular L4 let v be the visit and r the
routed row. The elected lane returns one to
the consumption counter at 4v + r. The other
fifteen readers of r make the same return
independently. If there is a successor, the
lane waits for at least 48 contributions at
4v + r + 4 in the production array. This
covers all three groups of sixteen producers.
Both arrays stay indexed in words. The final
visit returns its credit and never polls one
past the end.

For supplemental L4 each visit reads one pair
of columns out of eight. Each reader checks
the final transfer on every visit. Only the
eighth visit in a set publishes a return.
Only if there is another set does that lane
wait for its six contributions. The two
supplemental readers return to the same group
of indices. The first publication check for
each path remains in the cold copy routine.

## Independent tests

A CPU extraction ran the actual role, visit
count, initial acquisition and new step
fourteen code. I replaced the instructions
with checked operations, including the
thresholds and pointers. It covered all 32
grid counts and sampled the start and end
of a complete bundle for each of the 5040
main and 720 side assignments. The resulting
15077088 visits had 326112 initial checks,
14821088 returns and 14494976 later polls.
Seven injected errors failed independently.
They included missing the last transfer wait,
using the wrong group number, skipping an
elected thread and indexing beyond the drain.

I added separate return and acquire vertices
to the dependency graph so that the order was
explicit. I checked the incoming edges for the
current transfer and commit, both successors,
and the path to step zero for the next visit.
The 32-grid closing graph covered 417635856
events and 728922136 edges. It had 526448
returns and 526382 following acquisitions,
a difference of exactly 66 for the final
regular and supplemental readers. There were
no cycles or mismatches at one, eight or 32
grids.

I also stress tested the order by changing the
modeled L3 publication from step two to fifteen.
The new ordering still completed in this case.
Adding the old requirement for the next
publication before the current return made a
cycle. This result is for the deliberately
delayed producer. It does not imply a deadlock
in the control. Across both pairs there were
sixteen negative graph cases and one acyclic
delayed case. The tests cover the modeled
events. They cannot establish hardware timing.

## Compiled kernels

Comparing all 55 device bodies against the
direct control identified two changes on each
compiler. Only the routed 4 by 4 and paired
closing paths differ.

| CUDA | Body | Registers before and after | Slots before and after |
|---|---|---:|---:|
| 13.4.92 | Main | 162 to 162 | 3424 to 3368 |
| 13.4.92 | Pair | 160 to 159 | 5032 to 5032 |
| 12.8.93 | Main | 163 to 168 | 3144 to 3128 |
| 12.8.93 | Pair | 168 to 168 | 3416 to 3416 |

The main CUDA 13 body still contains 112
saturated hidden matrix instructions, eight
saturated projection instructions, 32 multicast
and three private copy sites. Stack, spill and
local bytes were zero. Across the two images
1948 and 1820 inspected mixes had opposite
source register parity. I ran 73101 admission
scenarios, eight standard references, six
activation prefixes, three more Rust digests
and 512 small regression inputs.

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
