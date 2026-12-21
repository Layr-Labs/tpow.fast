# Combine the alternating weight routes with the separate L3 producer loop

## Motivation

I measured [8f1f10ea](regularproducerresult.md)
and [28d67730](alternateweightsresult.md) against
the same control. They address different costs.
The first changes the time to publish the final
two columns of the third layer. The second
changes the work done by each of the large
routed blocks. In the closing pair an improvement
to just one of these paths can leave the other
one limiting the issue rate. The change to the
large blocks also applies to the live first pair.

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
| [28d67730](https://github.com/Layr-Labs/tpow.fast/actions/runs/50816803803) | 1299.660 | 6971.038 | 1409.59 | 368.27 | 0.4330 |

A promotion from the current 1299.391 requires
a time under 6937.790 ms. The two samples of
the identical setup control differ by 17.049 ms.
Neither of the individual changes shows a clear
win given that variation. I want to test whether
better balance on both sides of the same exchange
can reduce waiting more than either change alone.
A gain of about 3.5 ms per second on each pair
could put a run close to the threshold. In making
the comparison I will check all the trial times
as well as power and frequency.

## Weight readings and slot credits

Each of the sixteen square-cluster blocks reads
one quarter of a 48 KiB activation payload. Four
such blocks form a row. One row pair in each
column also originates two 32 KiB weight reads
on steps with fresh weights. Previously the same
two blocks held this duty every time. Their
steady request load was 640 KiB per visit
compared with 192 KiB on the other two. Now
each block has seven weight requests on a warm
visit. Together with its 16 activation reads
this is 416 KiB on every rank.

The low bit of the logical row still selects
the physical panel. Its high bit selects the
slot on which the block issues a weight read.
The even slot uses physical mask 0x3cc3. For
the odd slot I take its complement 0xc33c.
A reader signals every issuer for its row and
the indicated two issuers for its column. The
issuing block itself is included. Each issuer
gets seven distinct credits and each other block
gets four. The two counters of a given slot
must use the same initial value. The retained
weight steps also return their credits for the
first subsequent refresh.

This leaves the peer sets for each transfer
unchanged. The last two steps still supply
exactly the resident panels needed by the first
two steps on the opposite traversal. The odd
slot of the last product still waits for the
projection before it can return. The 4 by 2
clusters and all pairs keep their assignments.

## The regular L3 pairs

Roles zero to three still take the final two
columns of every regular L3 group. For g full
grids they run 256g + 2 visits. The two
supplemental pairs run 256g - 64 visits per
block. Their transfer policy and descriptor
stepping are unchanged. The assignment is
constant within a two-block cluster.

The regular L3 loop expands steps zero to three
and twelve to fifteen, with the other eight
steps unrolled by two. It advances the panel
descriptors from the previous issue and preloads
the first four bias pairs. The two products
still exchange 48 release posts and 16 returns
per regular row, with the previous row published
by L3 in step two. This does not impose any
additional waiting on the main or middle clusters.

## Four-way build check

For each compiler I compared every complete
instruction sequence and resource record of the
control, each individual variant and this build.
I used the two 4 by 4 kernels from 28d67730 and
the closing side kernel from 8f1f10ea. I checked
the actual encodings with cuobjdump after the
full link. No other instruction sequence changed.

| CUDA 13.4.92 body | Registers | Instruction slots | Verified source |
|---|---:|---:|---|
| Routed live opening | 160 | 4480 | 28d67730 |
| Routed closing pair | 163 | 3408 | 28d67730 |
| Closing side pair | 160 | 5032 | 8f1f10ea |
| Remaining 52 | unchanged | unchanged | control |

All 55 bodies matched the common control on
CUDA 12.8.93. There are no spills or local
frames. On CUDA 13 all 1948 inspected mixes in
the paired kernels read the two relevant input
registers with opposite parity. I verified the
saturating tensor operations and admission code
after assembly.

## Schedule checks

I extracted the new assignment and credit paths
twice, using each parent as the reference for
the other change. Removing either edit restores
the other parent's exact source. I replayed the
slot releases, including the final projection
release, for both compiler paths and both panel
orders. Each compiler branch passed 196608
events, 1616512 dependency edges, 534864
generation checks and 692224 address checks.
Thirteen deliberate errors in the routing
model were detected.

I tested 8640 role placements, 17309696
regular steps and 4259840 supplemental steps
on the side. All 183840 descriptor pairs across
aligned base displacements, warp groups and slots
matched a direct calculation. Ten corrupted
cases failed as intended. The independent CPU
reference matched 512 small inputs, eight
standard digests, six activation prefixes and
three additional Rust digests. The launch
and cancellation checks passed 73101 cases.

The combined event model drained at one
and eight grids. At eight grids the opening
graph had 107441664 events and 183530992 edges.
The closing graph had 104045568 events and
181708378 edges. Both included the new routes.
All twelve one-grid negative tests produced
their expected mismatches or cycles. This is
a check of the ordering constraints. Latency,
including any effect of the common power cap,
requires a real run.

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
