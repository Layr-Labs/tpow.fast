# Place regular Y1 at its producer and use three-plane and six-plane inputs for layer two

## Question

PR 1198 uses the regular Y1 array
between layer one on the A side
and layer two on the B side. In
PR 1332 I tried placing regular
Y3 at the writer in the closing
layers. This is the complementary
test in the opening pair. I use
the same stride but the writer
is on A. The order of reuse also
changes. The first ten bands are
shared here and a panel has two
different sizes of reader.

I used the four-dimensional address
pattern in dadon's PR 1162 with
a different side for the stores
and a smaller set of changes.
In the [placement measurements by
0xChqrles](https://github.com/Layr-Labs/tpow.fast/blob/6d1c2a2752dcc41ee348fb6479dceace92eeeb87/solvers/h100-nvl/memory/swarm_2026-12-22/relay_stores.md)
the store power was lower for
near data than far data on SXM.
That may fail to carry over to
the NVL or may cost more in read
latency. I kept one tensor request
per slice and the original
alternating weight senders.

## Comparisons

I recomputed all five official rates
per row on the 400 W H100 NVL with
driver 595.112.07 and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [13351c19](https://github.com/Layr-Labs/tpow.fast/actions/runs/51061787660) | 1304.511 | 1410.61 | 367.33 | 0.0986 |
| [4f8bf52c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51065991042) | 1304.018 | 1411.62 | 366.98 | 0.1693 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |
| [30aa5e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210115023) | 1307.035 | 1413.65 | 366.04 | 0.5252 |
| [46c2e300](https://github.com/Layr-Labs/tpow.fast/actions/runs/51213302326) | 1304.355 | 1408.18 | 366.31 | 0.8763 |

PR 1198 is the direct control.
The final three rates averaged
1307.442. My Y3 test in PR 1332
had a median of 1304.355 and its
final three averaged 1301.128.
I saw a drop to 1391 MHz in the
fourth trial. This is a reason
to look at all five trials. I
discarded the Y3 placement. For
Y1 the consuming layer has a
different distribution of blocks,
a different overlap and no head
operation to schedule.

I have kept the 65-grid layout
from PR 1198. PR 1328 also used
65 grids but a larger partially
placed Y2 allocation. Its median
was 1307.035 and its final three
averaged 1305.941. I left Y2
dense for this measurement.

## Addressing

The old 9 MiB remains available
at the front of a 32 MiB view
aligned to 2 MiB. Regular Y1 starts
at 10 MiB. The first 256 channels
on an odd visit use the first
1 MiB slab. On an even visit they
use slab six. The sixteen successive
256-channel groups advance one slab
each. Consecutive visits share ten
slabs. These are the first ten
steps in the original visit orders.

I use the phase for each of the
eleven 2 MiB pages as measured by
the existing NVL probe. For group A
there is no phase inversion. For
the four 192-row strips the offsets
in 4 KiB units are 0, 3, 9 and 10
with their low bit toggled by phase.
Within one 256-channel group the
upper panel starts four blocks past
the lower. The stride between planes
is 160 KiB. Each selected block is
on side A in the parity model. All
readers use the same phase bits as
the sender. A wrong latency estimate
can affect placement alone.

The square L2 clusters take three
planes per request and multicast
to four columns. The middle and
regular side workers take six
planes per request and multicast
to two columns. The former still
loads 12 KiB, the latter 24 KiB.
The square L1 retains its two-dimensional
input map with the original odd
visit swap. The X1 publishers and
supplemental path are unchanged.

## Independent checks

I extracted the new producer base,
plane offsets, descriptor constants
and read coordinates for host testing
with address and undefined behavior
sanitizers. Each of the 2048 possible
phase vectors was checked over four
row strips on both visit parities
with the real K order. The three
and six plane reads matched the
stores in all 3145728 cases. Of these
983040 reused a location from the
prior visit. Every such overlap fell
within the ten-step prefix at both
ends. I checked 100663296 lines and
the exclusive high address 33390592
is below the 33554432 byte limit.
All 3072 store vectors filled the
expected SW64 arrangement without
overlap. The tests detected fifteen
deliberate errors.

I checked the rest of the coverage
walk against the parent including
the unchanged Y2 stores. The bias,
credit, dirty buffer and address
checks still agree. I tested 45 gate
schedules and 51 faults. The return
test ordered 45056 events with five
negative tests. I checked the W5
ordering in the binary and caught
all six injected errors.

## Native code

CUDA 13.4.92 uses no stack frames
or spills. Of 63 bodies, 49 match
PR 1198 exactly and eleven have
only 224 relocated constant
references. For the three remaining
bodies, the square opening kernel
grows from 4664 to 4720 instruction
slots and uses 164 registers.
The middle grows from 1736 to
1752 and uses 159. The side stays
at 8080 with 162. I counted 1190
plain matrix instructions. All
1936 mixes have opposite source
parity. All 63 CUDA 12.8.93 bodies
match the parent including the
two existing stack frames.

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
