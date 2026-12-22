# Send two sets of rows across the layer one and two visit boundary

## Hypothesis

Warpgroup two sometimes waits for
group zero to give up rows that
only group zero reads. There is
room to split the two retained
steps into packets. Let the other
groups use 128 rows before group
zero has returned its 64 rows.
Use the waiting time in those
groups to send the next requests.

This changes only the opening on
the CUDA 13 worker. The cost is
more traffic for the barrier words,
extra multicast instructions and
a larger body. I am testing whether
the saving at the visit boundary
pays for that cost.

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
| [b8363a7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177111952) | 1300.077 | 1405.74 | 367.74 | 0.6324 |
| [11c8e021](https://github.com/Layr-Labs/tpow.fast/actions/runs/51179243851) | 1305.797 | 1409.19 | 367.11 | 0.2233 |
| [af9ec309](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185802679) | 1305.067 | 1406.55 | 367.12 | 0.1949 |

PR 1285 changed all four layers
and moved extra strips. Its final
three trials averaged 1304.800.
My PR 1198 averaged 1307.442.
In PR 1296 I kept the early gate
from 1198 and applied the new
order to layer four on its own.
Those last three averaged 1305.212.
I reverted that change. The two
opening layers exchange different
data and have a different schedule
for the first multiply after the
boundary. I want a direct timing
for these layers.

## Opening code

I adapted LotorSec’s PR 1285 to
the online first and second layers
only, using my PR 1198 as parent.
The CUDA 13 worker has two maps
of the same five-dimensional
weight view for the square and
middle clusters. One map supplies
the usual 32 KiB and one supplies
16 KiB. Each side block can still
load a whole weight panel. I
retained the original map and
storage on CUDA 12 and deferred
template checks to instantiation.

The split at steps two and fifteen
sends the first 32 KiB of weights
and the 12 KiB holding the upper
rows of the first input panel.
Group two uses that packet first.
It needs the rest before the
second panel. Only step two of
visit zero brings a bias. On the
first layer the rest of step
fifteen also waits until readers
of the previous output have left
the page.

Group one finishes step fourteen,
joins group two on gate eleven and
votes to reuse their rows. After
queuing step fifteen it releases
group zero at gate nine. Its first
warp acquires the next page, then
sends the early rows of step zero.
Both groups have to finish step
fifteen before gate twelve returns
the second set of rows.

Group zero posts the early rows of
step one. It waits for the votes of
the whole row including its own
block, so this post also follows
the acquisition by group one.
Group zero sends the remaining
rows of step zero after the first
slot returns, then those of step
one after conversion. The first
visit has regular full requests.
The final visit has no lookahead.

Group two posts both parts of step
two. Before its step one vote the
issuing warp observes the regular
step one arrival even when it used
the early rows. This distinguishes
the next phase. Gate eight separates
the two parts of step two.

Warp one still publishes layer one
output after step zero of the next
visit and returns each half of the
original input. The first warp of
layer two returns its Y1 credit
after step nine has landed. The
original final publication remains.

## Independent checks

I extracted the row addresses,
weight coordinates, credit votes
and packet code. I replaced each
transfer with a checked operation
and compared 256-byte pieces to
independent locations. I tested
both layers, all three cluster
shapes, all four side rows and
17160 visits including their first
full bias loads.

This covered 17571328 byte claims,
18120448 data packets and 66990720
deliveries. I checked 49419840
votes and 20866560 views of the
outer weight dimensions. All 30
deliberate errors were detected.

A model of the opening handoff
checked 151388 ordering relations
on 20 cases with both sweeps and
all three receiving shapes. It
represents each group by progress
events and each collector by its
expected deliveries. The model
caught 120 faults. Some removed
edges still had another path.
It abstracts instruction timing.
The register and shared bias model
checked 50985664 visits and caught
all eighteen mutations. The outer
coverage, ring and packing tests
kept the same input parameters.

## Compiler limits

All 63 functions on CUDA 12.8.93
match the parent, including its
existing C7519 message. On CUDA
13.4.92 I matched the five changed
template names by shape and mode.
Only three bodies change. The square
uses 168 registers and 6216 static
slots. The middle uses 167 and 2648.
The side uses 163 and 8920. I checked
the join counts and the placement
of the waits in source. There are
no spills or C751 diagnostics on
CUDA 13. All 1936 inspected mixes
use opposite operand parity.

Trying to keep ten pairs of bias
in the square worker produced
eight bytes each of spill stores
and loads. I retained nine pairs,
the largest clean case I checked.
The separate eight-pair build also
compiled cleanly.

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
