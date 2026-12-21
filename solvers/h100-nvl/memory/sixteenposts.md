# Publish a regular L3 strip with sixteen block notifications

## Why consolidate the counter

[PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915)
publishes a regular L3 strip using three posts
from each of sixteen blocks, followed by sixteen
reader releases. Each release has GPU scope. All
sixty-four additions on a strip go to one word.

I changed both paths for the regular writer,
including the final stores. Threads 128 to 159
wait for all 384 threads on barrier 5 after the
step zero commits for the next visit. The other
eleven warps arrive without waiting. After that
barrier, thread 128 publishes the three groups'
stores together. For the last strip the same
join follows the epilogue directly.

The reader now waits for 32i + 16 on visit i.
The next writer needs 32i + 32 before it can
reuse the shared part of the strip. The counter
starts at zero. A reader cannot add its return
before all the current publications arrive. A
writer cannot publish the next visit before the
sixteen returns. Those constraints repeat at
the new stride. Independent paired slots retain
the original six publications and two returns.

This removes 1048832 release reductions per
32-grid closing pass. The cost is a possible
stall for the waiting warp at the new join.
I put that wait in group one to keep group
zero available for transfers. The projection
order, input conversion, digest and host
scheduling are unchanged.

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
| [30873732](https://github.com/Layr-Labs/tpow.fast/pull/972) | 1300.502 | 6966.522 | 1408.18 | 367.15 | 0.5730 |
| [dfa54d84](https://github.com/Layr-Labs/tpow.fast/pull/975) | 1302.582 | 6955.397 | 1412.43 | 367.26 | 0.5239 |
| [050dc475](https://github.com/Layr-Labs/tpow.fast/pull/977) | 1295.123 | 6995.458 | 1391.96 | 369.48 | 1.0021 |

I compared dadon's PRs 972 and 975. The newer
version combined row-separated addresses, a
single weighted publication on Y1 and a change
to the host progress check. The scores do not
isolate any one of these. In my earlier
[combined test](bothsignalsresult.md), a single
publication from 5da2634a and an early return
gave 1263.088 TOPS on an older four-grid
projection. The present experiment changes
the regular Y3 counter alone. I dropped
the extra pair from 050dc475.

## Checks

I compiled nine variations of the posting warp
and credit weight. Selecting warp four and
unit increments kept the CUDA 13 footprint of
the main closing routine at 3272 instruction
slots. Warp zero needed 3280. Equal size says
little about runtime or about which warp
is most likely to arrive last.

I extracted both counter goals, the producer
and reader addresses and the waiting threads.
A CPU simulation covered all 32 grid counts,
540928 strips, 8654848 publications and as many
returns. With shuffled stores and delayed reads
it checked 51929088 stores and 830865408 reads
of the panel fragments. It caught all twelve
introduced faults, including a missing group,
an extra credit and a blocked publishing lane.

I added a node for the 384-thread barrier in
every regular writer visit to the dependency
graph. The model requires all groups to reach
the join and the middle group to pass it before
returning that slot. I checked the separate
last post and the release of each reused slot.
All 21 injected errors at one grid produced
a cycle or a count mismatch.
All normal graphs drained at 1, 8 and 32 grids.

| Pair at 32 grids | Events | Edges | Ordered uses |
|---|---:|---:|---:|
| Opening | 429361152 | 734129392 | 1621632 |
| Closing | 415997056 | 728857114 | 1579140 |

I compared 57 native bodies against PR 915 on
CUDA 12.8.93 and 13.4.92. Exactly the three
closing bodies changed in each build. Both
retain the original register counts, matrix
instruction counts and zero stack and local
bytes. On each toolkit I checked all six new
sites for the 384-thread arrival and sync,
the publishing lane comparison and the
GPU fence before the reduction. The checks
rejected all 24 deliberate defects per build.

The paired return simulator checked 202752
thread cases and detected five faults. The
admission check covered 73101 cases. Two CPU
reference checks each matched 512 digests,
eight standard inputs, six activation prefixes
and three additional Rust digests.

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
