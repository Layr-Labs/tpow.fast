# Read and clear the four-strip ring with six early bias pairs and cyclic side loads

## Question

PR 1326 changes the two regular
side workers. Its last three
rated trials averaged 1306.789
TOPS. Can changing the traffic
for the projection sums improve
that result?

My PR 1251 already had the small
ring and the complete ordering
between the warps producing the
sums and those converting them.
In that test the conversion
loaded one vector and cleared it
with a second instruction later.
Here it exchanges the four words
for zeros as in toufic0710 PR 1321.

I kept the early projection
signal from PR 1198, the upper
weight split of PR 1209 and
the side read order of PR 1326.
The experiment is whether the
shorter lifetime of the sums and
the combined read and clear can
help on this schedule.

## Measured controls

I recomputed all five official
rates for each entry on the
400 W H100 NVL with CUDA 13.4.92
and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [ea5a52d7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51148490561) | 1305.839 | 1408.78 | 366.86 | 0.1813 |
| [c7264430](https://github.com/Layr-Labs/tpow.fast/actions/runs/51151818388) | 1304.708 | 1405.34 | 367.36 | 0.7407 |
| [50f7e057](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191254392) | 1306.097 | 1407.77 | 366.91 | 0.2848 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [50287e7d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207302159) | 1305.551 | 1410.00 | 366.70 | 0.4709 |
| [637486ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51207979943) | 1306.634 | 1410.41 | 366.27 | 0.3080 |

PR 1326 was 0.578 TOPS above
PR 1322 and 0.953 below PR 1209
by the official median. Those
differences do not establish a
benefit for the side copies.
Here I keep them fixed.

The last three rates averaged
1302.651 on my PR 1251, 1306.267
on the joined control in PR 1304
and 1306.237 in PR 1321. The
last two are too close to infer
any timing difference. They
also used different weight and
projection requests.

## Ownership

One strip has four rows of blocks.
Each row has 6144 words of sums.
A ring of four strips occupies
384 KiB. I leave the last three
strips and the supplemental rows
in their original precision for
the final consumer. I convert
the others to bytes in L3 as
the computation advances.

All twelve warps that contribute
to strip s must have completed
their reductions. Eleven arrive
at barrier five after all eight
paired updates. When there is
a successor, warp zero joins
in the following visit before
returning the Y3 reader credit.
On the L3 side the preceding
visit has already acquired that
credit before visit s plus three.

In that visit, the middle group
of each of 48 square L3 blocks
has 128 threads. The 6144 threads
own all 6144 aligned vectors in
a strip. Each exchanges one
128-bit vector at step one and
consumes the returned words at
step three. I use a relaxed
GPU-scope exchange. The ordering
still comes from the explicit
join and publication. L4 cannot
start the next reduction into
this slot until after the L3
publication.

## Checks

I regenerated the handoff model
and matched the dependency graph
to my PR 1251. Its full case has
846106880 nodes, 1487961882
edges and 1864032 ownership
checks. The early upper weight
transfer has a separate graph
of 45056 events. I checked it
for cycles and incomplete returns
and detected five injected faults.

I updated the host ring model
to clear at the read and check
the alignment of every address.
It covered all 823680 input
lengths for the batch split,
103626240 clear lines, 215181312
converted vectors, 221989248
retrievals and 105431040 deferred
reads. The optimized and sanitized
runs matched and the test caught
17 deliberately introduced errors.
The host test models an exchange
after proving unique ownership.
It cannot measure atomic latency.

I rechecked the upper weight
and activation destinations over
1065280 receiver visits on each
compiler path. The side address
test matched PR 1326 byte for
byte. I checked 50985664 bias
visits, including the reduction
from seven pairs to six.

## Compiler tradeoff

With seven or eight L3 bias
pairs the square closing code
spilled 16 bytes each way around
the atomic operation. Both five
and six pairs remove those spills.
I kept six. On CUDA 13.4.92
the square has 3840 instruction
slots and 168 registers. All 64
bodies have zero frames and no
spills. The extra body clears
the outstanding ring and side
ranges. All 1190 plain matrix
instructions remain and 1936
of 1940 mixes have opposite
source parity.

The disassembly has one static
128-bit exchange site followed
by the packed store. I checked
the eight paired reductions,
barrier five and the ordering
of gate ten before W5. The
gate test caught six deliberate
instruction changes. CUDA 12.8.93
keeps the original full array
with 63 bodies and the prior
24 and 56 byte frames.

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
