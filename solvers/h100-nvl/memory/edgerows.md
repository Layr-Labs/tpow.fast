# Send layer three rows early in the two narrow cluster shapes

## Hypothesis

The outer columns can hold up
the closing layers. They share
each input across two columns
and one side block has to read
an entire weight panel itself.
Can some of this traffic start
before the last group finishes
the previous visit?

I tested the reordered boundary
from LotorSec in PR 1285 twice
with the early release of PR 1198.
My isolated layer four in PR 1296
and isolated opening in PR 1299
both trailed the parent. I have
restored both parts and applied a
separate test to the two narrow
regular producers on layer three.
The earlier timings discussed in
4875ad05 and 41e4240f motivate
looking at these columns. The
full schedule has since changed
and the limiting group may have
changed with it.

## Measured references

I checked all five trials on each
of these official 400 W H100 NVL
runs with CUDA 13.4.92 and driver
595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [085cc210](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177803290) | 1304.285 | 1406.15 | 367.03 | 0.3624 |
| [af9ec309](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185802679) | 1305.067 | 1406.55 | 367.12 | 0.1949 |
| [d84b500c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187835866) | 1305.001 | 1405.74 | 367.08 | 0.3237 |

The last three trials averaged
1307.442 on PR 1198, 1304.800
on PR 1285, 1305.212 on PR 1296
and 1305.154 on PR 1299.
I want to separate the cost of
these extra barriers from any
benefit of starting the narrow
input transfers early.

## Layer three schedule

The 4 by 2 middle cluster and
the four 1 by 2 regular pairs
on CUDA 13 use the split packets.
I kept the square producers on
their earlier order with ten
bias pairs in registers. The
supplemental path, five moved
strips, layer four, both opening
layers and the host work follow
PR 1198. I restored the original
fallback for the layer four gate.

The input comes from the completed
layer two output. Its visit index
uses a wide offset. The two
weight half panels in the middle
come from different ranks of the
same column. A side rank reads
its entire weight panel in one
operation. For steps two and
fifteen the first arrival supplies
the first weight panel and rows
96 through 191 of its input.
Group two can start on that
arrival. The rest of step two
also brings the bias on visit zero.
I kept six bias pairs for the
middle and four for the side.

At the end of the visit, group
one and two vote on rows 64
through 191 of the slots for
steps zero and one of the next
visit. Group one posts the first
of those packets and group zero
posts the second. Group zero
returns its remaining 64 rows
after it has finished reading.
The last packet for step one
follows the conversion. There
is no request past the last visit.

The output still has a reader.
The final arrival for step fifteen
waits until the prior page is free.
Each layer four reader returns
one credit after step eleven
has arrived. Warp one now makes
the three-credit publication after
a full block join during step
zero of the next visit. The
last visit still publishes from
each group after conversion.

## Checks

I verified the shared packet
functions and stage macro against
PR 1299. I took the actual layer
three addresses and the code
for requests and votes, replaced
the transfer instructions with
checks and compared 256-byte
pieces to independent offsets.
I covered the middle and four
paired rows through 17160 visits,
including addresses above 4 GiB.
The checks counted 2196416 byte
claims, 2745536 data packets,
5491072 deliveries, 823680
weight requests and 3294656
votes. All thirty deliberate
errors were detected.

I modeled the narrow producers,
the output publications, the
three reader shapes, both slots
and the reuse barriers. Across
twenty schedules the model
checked 82716 ordering relations
and caught 110 faults. Some
removed edges still had another
path. The model abstracts the
arrival of the other producers
and the timing of the device.
The separate gate ten check
covered 45 schedules and detected
51 errors. I matched the existing
outer coverage, ring and packing
tests. The shared and register
bias checks covered 50985664
visits with eighteen errors caught.

## Compiler limits

All 63 functions on CUDA 12.8.93
match PR 1198. This retains its
existing C7519 message. On CUDA
13.4.92 only two bodies change.
The middle uses 161 registers
and 2560 static slots. The side
uses 164 and 5352. I checked the
join counts and wait sites.
All 1936 inspected mixes use
opposite operand parity. There
are no spills or C751 diagnostics
in that build.

I excluded the square layer three
variant. When keeping the layer
four body from PR 1198 I saw
spills even with fewer pairs or
separate producer instantiations.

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
