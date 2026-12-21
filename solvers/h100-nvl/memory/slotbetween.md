# Return the previous L4 slot between the final two matrix commits

## One return, two unrelated waits

The active L4 kernel in [my PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915)
executes sixteen K256 steps in each tile.
At the turn, group zero can be waiting
to request the next input. Its local
barrier requires a return from group two.
Group two does not make that return until
it has issued all eight operations of
step fifteen. The return is for step
fourteen, whose operands occupy a
different slot.

In [af01e894](midcommitresult.md) I
moved the signal to the middle group
after just four operations. That change
fell between two timings of identical
source. Here I leave that signal after
all eight and change only when group two
returns the previous slot. My aim is to
let group zero start the next transfer
and its last eight operations sooner.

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

## Safety of the early return

Group two carries the single step
fourteen commit into step fifteen.
After the first four operations of
step fifteen it commits again. The new
wait permits at most one outstanding
group, so the step fourteen operations
have retired. At that point all three
groups are allowed to contribute their
own returns of slot zero. The same
96-thread gate and the same remote
arrivals control the next transfer.
The other two groups still wait for
their own step fourteen reads before
their returns.

Both halves of step fifteen use slot
one. After the second commit, group two
still signals group one and waits until
at most one batch remains before writing
the projection weights over its first
consumed panel. The separate group
barrier, copy, receipt check and the
last wait for zero batches remain.
There is no second return of slot zero
after the last commit. The last visit
uses the same rules even when the next
request is absent.

## Compiler and timing risks

I screened eight arrangements on the
original worker. Each spilled four bytes
and reloaded four bytes with an eight-byte
frame. I repeated the test with just
the L4 initial request from [PR 958](https://github.com/Layr-Labs/tpow.fast/pull/958).
The prologue is the only call requesting
step zero of the first visit. Later
requests for step zero can assume reuse
of the weights and wait for an empty
slot. This removes unreachable code.
It also makes this a combined comparison
against PR 915.

I inspected the CUDA 13.4.92 code in
the resulting kernel and in the control
with only that first request specialized.
Slots are zero based.

| Operation | First request only | With earlier return |
|---|---:|---:|
| Step fourteen commit | 2476 | 2476 |
| First step fifteen commit | 2577 | 2577 |
| Wait for step fourteen | 2592 | 2579 |
| Group two return instruction | 2599 | 2586 |
| Second step fifteen commit | 2589 | 2600 |
| Signal to group one | 2591 | 2602 |
| Wait before projection copy | 2602 | 2604 |
| Projection copy | 2621 | 2623 |
| Wait for zero | 2635 | 2638 |

The move advances the return by thirteen
instruction slots. It delays the second
commit by eleven. A wait may take many
cycles, so these slot distances are not
a speed estimate. I checked the group
predicate, both branch targets, the
two four-operation commits and the
separate wait for the reused panel.

## Validation

I compared the request test against
the L4-only control byte for byte. It
covers 11351040 visits and 181616640
requests, with twelve injected errors
caught. I checked every combination of
a full drain and the maximum permitted
outstanding batches at seventeen waits
of group two. The 131072 cases check
the two slots, the first reads of the
last panel and the final drain. Seven
deliberate errors were detected.

I added the two new dependencies in
the graph for every routed L4 visit.
The low commit and the previous read
retirement are both required before
the return, which precedes the high
commit. I checked for the edges to the
joint return and the next request.
Graphs for one, eight and 32 grids
had no cycles or count errors. Fifteen
existing faults and four new reversed
edges were detected.

| Path at 32 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 429361152 | 734129392 | 1621632 |
| Closing | 415472640 | 728332762 | 1579140 |

I checked the full 13.4.92 build against
PR 915. Only the main closing kernel
changed, from 3272 to 3264 slots, with
168 registers. All 57 kernels match on
12.8.93. Both builds have zero frame
bytes, saturation and opposite register
parity on all 1948 and 1820 checked
multiply pairs. I traced the projection
operands and detected six faults. The
paired path passed 202752 thread cases
and detected five faults. The admission
test passed 73101 cases.

Two CPU reference calculations matched
512 digests each, eight standard inputs,
six intermediate prefixes and three
Rust digests. The second used the pooled
order on sixteen matrices.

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
