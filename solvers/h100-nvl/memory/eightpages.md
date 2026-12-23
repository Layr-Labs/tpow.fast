# Reduce the distance between middle activation planes from 128 MiB to 16 MiB

## Experiment

I tested the longer batch in PR 1395. Its
two opening and closing shapes use the same
static instruction counts as PR 1393. The
middle of a visit spans six widely spaced
locations. In the 128 MiB layout the distance
from first to last is 640 MiB. The two planes
written by a single warpgroup are separated by
128 MiB. A smaller distance requires more handles
and more setup. I want to isolate this tradeoff
with the same number of visits, strips assigned
to each shape, tensor requests and synchronizations.

In PR 1380, 0xChqrles reported that the cost in
the first two layers grew with the distance between
pages written together on their NVL. They measured
a 16 MiB first translation level entry and a small
extra cost on a miss. They also showed that changing
the handle size on its own had little effect on
isolated dependent reads. My aim here is to change
the pattern of writes under load. A shorter pitch
can also change the address bits used for memory
partitioning. The probe still decides the 4 KiB
choice at setup. It makes no promise about the
rate on any particular allocation.

My PR 1395 scored 1307.059. Its five rates were
within 0.2170 percent of one another by the published
spread metric. Its last three averaged 1307.957,
3.496 higher than in PR 1393, but the official
median was 0.017 lower. Neither build demonstrated
enough of an improvement to qualify for promotion.
In PR 1395 the five measured setup times were
0.713 to 0.809 seconds. Those provide a reference
for the cost of the new allocation.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [eae5564b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51200291613) | 1304.737 | 1415.60 | 359.27 | 0.5693 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |

## One constant

The only changed line selects eight 2 MiB pages
per virtual memory handle. A group is still six
handles. It now covers 16 strips in 96 MiB.
Each handle holds one plane for each of the
eight strip pairs. A store pair has 16 MiB between
its starts and the longest distance in the group
is 80 MiB for a single panel.

In the prior build, 7392 strip pairs rounded up
to 7424. Here 7392 divides by eight exactly.
There are 924 groups, 5544 independent handles,
44352 physical pages and 93012885504 bytes. This
saves 384 MiB of padding. There is no second mapping
of any handle. The full physical footprint is the
same as in my PR 1317. That build created one
handle per page and took over nine seconds to set
up. Reducing the number of handles by a factor
of eight from PR 1317 should limit setup work.

For a strip number s the group number is s / 16
and the slot within that handle is s modulo 16
in MiB. For plane j of one panel the relative byte
address before choosing the 4 KiB location is

~~~
((s / 16) * 6 + j) * 16777216 + (s % 16) * 1048576
~~~

The high fields do not overlap the 4 KiB selection
or the row and panel bits. Three consecutive plane
numbers still make a square transfer and six make a
narrow transfer, each using its tensor map with the
new pitch. The per-visit line remains in 128-byte
units. The distances do not change the multicast
masks, byte counts, advance order, memory fences
or any product, bias or pack operation.

## Checks on the mapping

The independent model used both possible local
phases. It checked the full 22708224 plane positions
and 5813305344 factored vector stores. The largest
end address was exactly the allocation size. A
second walk compared 42390464 writes, closing
inputs and projections apiece and 1356494848 panel
reads over complete and partial batches.

The check of the actual regular precomputation
compared it with the original line and independent
addresses for every plane. It included lengths
15, 16 and 17 around the new group edge. This
covered 3192 walks, 9954000 visits, 159264000
requests and 637056000 individual planes.
All three tests ran with address and undefined
behavior sanitizers. They detected nine changes to
the plane model, ten to the end-to-end walk and
thirteen to the saved-line calculation.

The allocation mock covered 66782 scenarios. The
128 original sets of page preferences all reached
the remapped path with these smaller groups. The
first test expected at least one of the patterns
to miss the agreement cutoff. That assumption
was false for the eight-page handles. I added two
cases that invert one in eight observations on
the second pass. Both reached the fallback, as
expected. I also checked the exact ninety percent
boundary, the allocation time limit, memory
headroom, partial maps, failed permission changes,
unmapping and release of individual handles.
All 66654 expected failure cases unwound cleanly.

## Scheduling and compiled code

I compared the regenerated model sources for the
opening credits, dispatch, coverage, ring, bias and
ordering against PR 1395. All six and the schedule
header were identical. The full model at 14784
opening steps had 756112896 events in the opening
and 731691264 events in the closing. All 22 positive
cases had complete credits and no cycles. The
28 negative ordering tests were detected.

59 of 65 CUDA 13.4.92 device bodies and 58 of 64
CUDA 12.8.93 bodies matched PR 1395 byte for byte.
On CUDA 13 the square opening and closing remained
at 4688 and 3808 instruction slots using 164 and
168 registers. There are 1190 plain matrix
instructions and no spills or frame. The release
and ring checks detected six and sixteen native
faults. The 80 bytes of CUDA 12 frame remain in
the square opening. I matched the staged CUDA 12
build to the local one on all 64 device bodies.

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
