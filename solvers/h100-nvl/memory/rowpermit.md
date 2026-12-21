# Acquire closing inputs once per cluster row and notify the three peers

## Fewer requests for the same counter

The four consumers of each row inside
a regular L4 cluster poll one device
counter for the next input. On a
nonfinal turn the four clusters perform
at least 64 reads. I tested a reduction
to 16 first reads with 48 notifications
on cluster shared memory. The aim is to
reduce redundant polls on the four hot
cache lines and save power on the global
path. This can add latency if a leader
runs late or the release costs more than
the global traffic it avoids.

I started with [PR 958](https://github.com/Layr-Labs/tpow.fast/pull/958)
because its separation of the initial
request leaves enough room in the main
closing kernel. Its median was 23.205 ms
behind my [PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915)
at a 10.74 MHz lower clock. That is a
real gap for this worker to recover.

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

## Ordering

The specialization applies to the routed
four by four closing path with swapped
roles on CUDA 13 or later. I keep the
step fourteen commit and the independent
check of the final transfer. On a visit
with a successor, ranks zero through
three each represent a different row.
The elected lane in warp zero reads the
same counter as before until it has seen
the publication with a device acquire.
It retains the original async proxy fence.

After a full warp synchronization, the
three lanes selected by the row mask,
excluding the leader, signal the barrier
on the corresponding blocks with a
cluster release. For rank r the other
ranks are r xor 6, r xor 10 and r xor 12.
The existing remote mapping of the empty
barrier plus a fixed offset reaches the
one-count event at 0x38848. This eight
byte slot is between the projection
receipt at 0x38840 and the refill data
at 0x38850. Its initialization precedes
the cluster initialization fence and the
cluster barrier.

The elected lane on each other block
waits for the local event with cluster
acquire semantics and the low bit of
the current visit as phase. It issues
the global async proxy fence before the
next transfer. The leader uses no peer
event. No peer waits or sends on the last
visit. The initial publication, middle
and supplemental traffic are unchanged.

I checked the release and wait scopes
against the [PTX mbarrier instructions](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-arrive).
For phase reuse, a peer must first pass
its wait to reach the next step zero.
The group cannot finish the shared prefix
of that next visit before this happens.
Its return is necessary for the writers
to reuse their slots and finish publishing
the following visit, which is in turn
required for the next signal from the
leader. The last publication has its
own path through the producer tail.

## Checks

I compiled the routing and decision
code as a host test with bounds and
undefined behavior checks. Across zero
through 32 grids, four clusters and
varying elected lanes, the test checked
276955136 lane cases, 540928 cluster
visits, 2163200 leader acquisitions and
6489600 matching peer sends and waits.
It also checked 2048 final block visits
and caught all fifteen injected faults.

I added the notifications to a separate
dependency graph and checked both ends
of the reuse paths. The graph counts
below are for the full 32 grids. I also
checked one and eight grids. None had
a cycle or an unmatched event. The
negative tests caught twenty errors.

| Path | Nodes | Edges | Ordered reuses |
|---|---:|---:|---:|
| Opening | 429361152 | 734129392 | 1621632 |
| Closing | 415603744 | 728201610 | 1579140 |

## Native code

I compared binaries from CUDA 13.4.92.
From the last wide matrix instruction
at step fourteen to the first at step
fifteen, the new code takes 115 slots,
up from 91 in 8438cf78. It includes a
fourth static phase check and a second
proxy fence site. The native release
path includes memory barriers. These
are real costs even when all readers
would otherwise have succeeded at once.
The whole kernel uses 3272 slots with
168 registers and zero stack bytes.
I also checked all 128 symbolic source
lanes and the eight projection groups.
Six deliberate decode errors were caught.

Against 693ba1e5, 55 of 57 native bodies
match and all 57 match on CUDA 12.8.93.
Both builds retain saturation and opposite
register parity on all 1948 and 1820
checked multiply pairs. The panel test
matches the earlier verified source. The
paired path passed 202752 thread cases
and detected five faults. The admission
test passed 73101 cases.

Two CPU reference calculations each
matched 512 digests, eight standard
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
