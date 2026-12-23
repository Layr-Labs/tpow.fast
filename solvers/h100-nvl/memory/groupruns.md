# Place six activation planes in matched 128 MiB runs with nine early bias pairs

## Comparison

The last test of my 56-grid activation layout used
one allocation handle for each physical page. It
measured a high clock but setup took over nine
seconds per invocation. Its last three measured
rates averaged 1303.340 TOPS.

I revisited this after 0xChqrles published PR 1380.
Across PR 1380, PR 1384 and PR 1388 all ten top-level
source files matched. Their official medians averaged
1306.883 TOPS. The last three trials of each averaged
1306.721, 1306.915 and 1306.668 TOPS respectively.
That is a tighter range than the three medians. Those
runs changed the batch size and the transfer order
together with the activation layout.

I merged the changes from PR 1195 to PR 1380 into
my PR 1376. I retained the opening's alternating
32 KiB weight transfers because splitting them again
cost 2.819 TOPS in my earlier PR 1306 comparison.
PR 1391 appeared during this test and also combines
the new memory layout with the four-strip ring and
cyclic side reads. Its last three trials averaged
1307.098. My version uses the earlier projection
release, the regular two-dimensional closing weights
and three senders on the last upper weight. It also
keeps nine early L3 pairs and the split reads for
the bias used in the exchange.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [217247a2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51248099344) | 1304.836 | 1405.95 | 367.52 | 0.4679 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |

## Page and transfer layout

There are 10296 visits at full length, each with
four tile rows. A pair of visits uses six pages.
One handle contains 64 pages and one group of six
handles serves 64 pairs. I round the pair count up
to 5184 for whole groups. This takes 81 groups of
six handles for a total of 31104 physical pages and
65229815808 bytes. There are no repeated mappings.

Each panel of 192 by 128 signed bytes is stored in
six 4096-byte planes at a fixed 128 MiB stride.
The paired visits use different 1 MiB halves of
every page. One bit chooses between two locations
of each plane. During setup, the worker measures
the preferred parity on each page. It groups handles
with similar patterns. Each group chooses a common
parity per page index with a majority count over the
six handles. The selection only changes the physical
location. Both the producer and consumer use the
same table.

The opening forms the common part of the address
once per block. It prepares the final address at
step two on CUDA 13. The regular L3 path computes
the 128-byte input line before waiting for a free
slot. The square path reads three planes at once,
and the two-column path reads six. Supplemental
packets use the final rows of the activation buffer.
The full bundle has 9987 regular visits and 309
supplemental packets, or 9888 supplemental visits.
I restored the dense fallback guard of PR 1317 and
clear the sample output before each pass. The
ordinary layout remains available upon failure of
allocation, mapping or calibration.

## Independent checks

I extracted the page grouping and allocation code
into a driver mock with address and undefined behavior
sanitizers. It checks virtual ranges, physical handle
ownership, access state, unmapping, cleanup, the
majority bit and the second sample's 90 percent
threshold. I tested failures of creation, mapping
and access at every index, both mapping passes,
timeouts, missing memory, a bad second measurement
and two forms of unmapping. Of 6184 cases, 117 kept
the mapping and 6067 went to fallback, including 11
with patterns below the acceptance threshold. This
models the decisions and cannot predict hardware
affinity.

I checked both bit choices for every pair. The
independent address calculation agreed on 15814656
planes, including the 64-bit store offsets and 32-bit
line coordinates. The upper byte bound was 65154318336
because the last 36 pages of each handle in the final
group are padding. I checked the three-plane and
six-plane source ranges and the destination offsets,
including the consecutive columns in a panel pair.
The vector test checked each thread's base separately
from its eight fixed displacements.

A second test walked the producer and consumer
assignments. It matched 26592704 stores, L3 outputs
and projections each and 850966528 panel reads.
All 494208 positive lengths were covered by the
dispatch test. The host model ran 1290813 schedules.
The opening credit check covered 300220416 cases.
The bias check covered 30778048 visits and verified
1969795072 words. The tests for coverage, ring,
planes, host, credit, walk and bias detected 92
injected faults in total.

At full length the opening and closing event models
had 526578624 and 509581632 events respectively.
Both were acyclic and matched all tested credits.
The ring and packing model matched 173988864 reads
and 63258624 deferred reads. These checks complement
the official conformance and timed audits.

## Compiler boundaries

With all ten earlier L3 pairs the CUDA 13 square
closing kernel required a 16-byte frame and 16 bytes
each of spill stores and loads. Nine pairs fit.
On CUDA 13.4.92, 55 of 64 existing device bodies
matched PR 1376 byte for byte and there is a new
initialization kernel. The square opening grew
from 4664 to 4688 slots at 164 registers. The
square closing went from 3792 to 4040 at 167
registers. All 1190 plain matrix instructions
retained their order by shape. I verified the
release, read and clear ordering and rejected
six gate and sixteen exchange mutations. There
are no frames or spills on this build.

The CUDA 12.8.93 build prepares the store at step
fourteen. Its 80 bytes of frame are now all in the
opening kernel. PR 1376 used 24 in the opening and
56 in the closing. That change was also present
in my eight-pair layout build. I kept the original
linear closing weight path for that compiler. All
64 staged bodies match the local build.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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
