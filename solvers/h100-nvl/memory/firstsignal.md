# Signal the middle group before the last L4 slot return wait

## Where the middle group can start

[My PR 967](https://github.com/Layr-Labs/tpow.fast/pull/967)
returned the slot used by step fourteen
between the two commits of step fifteen.
That lets group zero proceed sooner, but
also adds a wait before the second commit.
The middle group waits on barrier four
until group two has made that second
commit. With both changes in place the
new wait might simply move the delay to
the middle group.

I moved the signal for group one ahead
of the wait for the previous slot. Now
group two can finish the previous reads
and return slot zero while group one can
start its eight operations on slot one.
This could also increase contention
before group two gets its second commit
through. The direct control needs to
save 18.937 ms per trial to clear the
1305.887955 TOPS gate, or about half
a percent if only the closing half of
the workload improves.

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
| [8438cf78](https://github.com/Layr-Labs/tpow.fast/pull/958) | 1298.969 | 6974.742 | 1402.91 | 368.53 | 0.9876 |
| [af01e894](https://github.com/Layr-Labs/tpow.fast/actions/runs/50791446971) | 1298.796 | 6975.675 | 1406.96 | 368.30 | 0.2696 |
| [8afe62a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50918399370) | 1302.333 | 6956.727 | 1412.23 | 367.09 | 0.5432 |

[PR 967](slotbetweenresult.md) exceeded
the gate on one measurement out of
five. The [earlier signal alone](midcommitresult.md)
used a different return sequence.
This test holds the slot return from
PR 967 fixed. It retains the specialized
first request from the L4 part of
[PR 958](firstrequestresult.md) and
the opening and closing storage layout
of PR 915. The first two comparisons
above differ by 3.174 TOPS even with
identical sources.

## Order in the routed closing kernel

In the CUDA 13 build, group two commits
the first four operations of step fifteen
and signals barrier four. This barrier
only coordinates the start of group one.
It cannot return either shared slot or
grant permission to copy weights.

The wait for at most one batch leaves
the first four operations of step fifteen
eligible to run. All operations of step
fourteen must already have finished when
the group contributes to returning slot
zero. All three groups must still meet
at the original 96-thread gate. Group
two then issues and commits the remaining
four operations. The next wait for one
batch makes the first four operations
safe to overwrite in group two's private
slice. The copy still follows barrier
three. All groups must wait for the
weights and finish their projection reads
before they can return slot one.

| CUDA 13.4.92 instruction | PR 967 | This worker |
|---|---:|---:|
| Step fourteen commit | 2476 | 2476 |
| First step fifteen commit | 2577 | 2577 |
| Signal to group one | 2602 | 2579 |
| Wait for step fourteen | 2579 | 2580 |
| Group two return of slot zero | 2586 | 2587 |
| Second step fifteen commit | 2600 | 2601 |
| Wait before projection copy | 2604 | 2604 |
| Projection copy | 2623 | 2623 |
| Wait for zero | 2638 | 2638 |

The signal moved 23 instructions earlier.
The copy has the same location in both
images. The compiler layout alone cannot
measure latency. I verified the branch
predicate and destinations, each commit
and both separate waits for one batch.

## Validation

Only the main closing kernel changed
from PR 967 on CUDA 13.4.92. The text
of the native instructions differs at
25 slots from 2578 through 2602. It
keeps 3264 slots, 168 registers and
zero frame bytes. All 57 kernels are
byte-identical to PR 967 on 12.8.93.
All matrix instructions use saturation.
All 1948 and 1820 inspected multiply
pairs use opposite register parity.

I replayed 11351040 visits covering
181616640 input requests and detected
twelve injected errors. I simulated
131072 completion combinations for
group two's waits. All seven faulty
commit or return sequences failed.
I traced the 128 accumulator inputs,
32 bias pairs and 32 packed words of
the eight projection instructions.
Both builds of the comparison using
CUDA 13 gave the control's lane order
and detected six injected errors.

The new graph requires group one's
first commit to follow group two's
first commit. The projection still
requires its second commit. The
one-grid checks detected twenty faults,
including the reversed signal edge.
Graphs at one, eight and 32 grids
were acyclic with matching counts.

| Path at 32 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 429361152 | 734129392 | 1621632 |
| Closing | 415472640 | 728332762 | 1579140 |

The paired return simulation passed
202752 thread cases and detected five
faults. The admission model covered
73101 inputs. Two CPU reference runs
each matched 512 digests, eight standard
inputs, six intermediate prefixes and
three Rust digests. The second used the
pooled order on sixteen matrices.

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
