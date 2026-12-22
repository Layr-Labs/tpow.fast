# Halve the depth of each opening weight request on the three-source closing worker

## Hypothesis

A pair of shorter weight transfers
can reduce the delay from one
slow sender. The cluster still
receives exactly the same data
and the application still waits
for the whole packet. This tests
the transfer size separately from
changing the credit protocol.

## Prior evidence

I read the
[opening transfer measurements](https://github.com/Layr-Labs/tpow.fast/blob/a9fcc400691847d96b576a704717bc5dde7d4715/solvers/h100-nvl/memory/swarm_2026-12-22/round5_port_split.md)
published by 0xChqrles in PR 1150.
On c526d140 the author measured
about +0.35 TOPS in two private
eight-pair comparisons on H100 NVL.
Fifteen of the sixteen differences
favored the split. Including the
later layers lost most of the gain.
The change is small and the code
has changed since those tests.

These are independent official
measurements on the 400 W H100 NVL,
using CUDA 13.4.92 and driver
595.112.07. I recomputed each
rate from the recorded times.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [97d416ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51182284278) | 1303.117 | 1399.26 | 368.06 | 0.5279 |
| [e5db5074](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187148790) | 1306.107 | 1407.57 | 367.35 | 0.2127 |
| [d84b500c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187835866) | 1305.001 | 1405.74 | 367.08 | 0.3237 |
| [6ec48b6b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51188506885) | 1305.589 | 1407.57 | 367.19 | 0.2364 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |

The same ten sources appeared
in PRs 1195, 1291 and 1298. The
variation across those runs is
larger than the effect of this
one change in the earlier tests.

My PR 1299 used a second map for
half panels within a reordering
of the opening layers. It reached
1305.001 TOPS and I reverted the
reordering. Here I test a single
map for the two halves on my PR
1209. It has the three sources
on the early weight transfer of
layer four and the release from
PR 1198. Their last three trials
averaged 1307.292 and 1307.442.
My earlier PR 1181 averaged
1305.835 despite the higher
five-trial median.

## Implementation

I changed only the live first and
second layer weight requests on
CUDA 13. The existing map has
five dimensions. Its fifth depth
changes from two to one. The
starting coordinate of the first
piece is still four times the
panel plus bit one from the high
bit of the column index. This
number is even. The second piece
uses the next coordinate. The
largest base is 126 and the last
piece is inside the extent of 128.

The fifth global stride is 256 KiB.
Each piece gathers four 4 KiB
regions into a 16 KiB interval
in shared memory. The slowest
dimension is still outermost in
the packed destination. Two
contiguous intervals cover the
same 32 KiB at the same address
as before. Each uses the existing
destination mask, barrier word
and cache hint. Side blocks still
receive both panels privately.
The closing weights stay linear.

## Checks

I compared the request and writer
expressions after extracting them
from the actual worker. I covered
all panels, column groups and
roles, both values of every phase
bit and all 256 vectors in each
4 KiB block. The computed addresses
matched in both toolkit paths.
The combined checks including
the other map expressions covered
10485760 weight vectors and
17308160 activation half panels
per path. I used 17160 visits
in the opening and 16645 for the
regular closing. The tests caught
15 injected errors on CUDA 12
and 17 on CUDA 13. The two
extra faults affect the second
transfer only.

The coverage, walk, host, dirty
buffer, credit, graph, bias and
channel tests match earlier
controls after path normalization.
I also verified the three-source
return graph with 45056 events,
64 early votes and 80 later votes
per cluster. All five deliberate
graph errors were detected.

## Compiled code

I compared the native functions
with PR 1209. On CUDA 13.4.92
only the three live opening bodies
change. The number of five-dimensional
transfer sites doubles in each.
The register counts and counts of
barrier instructions stay the same.

| Shape | Registers | Slots | Old sites | New sites |
|---|---:|---:|---:|---:|
| Square | 164 | 4824 | 22 | 44 |
| Middle | 159 | 1824 | 7 | 14 |
| Side | 162 | 8248 | 14 | 28 |

I checked the same split on PR 1198
and PR 1181. The three opening bodies
on PR 1198 match this build exactly.
The separate PR 1181 build using
saturation also keeps the counts
of weight requests and registers.
I left both as offline checks.

The selected CUDA 13 build has
1190 plain matrix sites and all
1936 inspected mixes use opposite
operand parity. There are no
spills, frames or C751 diagnostics.
On CUDA 12.8.93 a single depth-two
request remains. All 63 bodies
match the parent and keep its
existing C7519 message.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 63 bodies.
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
