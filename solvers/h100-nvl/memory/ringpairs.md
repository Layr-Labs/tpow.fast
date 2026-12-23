# Keep seven early L3 bias pairs across a four-strip exchange with dense closing weights

## Reason for this test

The conversion of the projection
takes four words from an atomic
exchange and stores one packed
word. Keeping the addresses and
biases live together competes for
registers with the matrix result.
In my PR 1329 I reduced early
L3 bias loads to six pairs to
avoid spilling on that exchange.
The experiment here is to bring
more of those loads back into
the overlap with the last matrix
group. Even a small gain needs
to be checked against the scatter
in repeated runs.

## Evidence

I recomputed all five trial rates
on the H100 NVL at 400 W with
driver 595.112.07 and CUDA 13.4.92
for each row below.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [e6ff8a96](https://github.com/Layr-Labs/tpow.fast/actions/runs/51132410208) | 1306.379 | 1408.18 | 367.16 | 0.2465 |
| [c7264430](https://github.com/Layr-Labs/tpow.fast/actions/runs/51151818388) | 1304.708 | 1405.34 | 367.36 | 0.7407 |
| [50f7e057](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191254392) | 1306.097 | 1407.77 | 366.91 | 0.2848 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [a4c7aa61](https://github.com/Layr-Labs/tpow.fast/actions/runs/51210830849) | 1306.482 | 1410.00 | 367.23 | 0.3055 |
| [8e5ac3b1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51218280252) | 1305.649 | 1405.74 | 367.44 | 0.2984 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [618825f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230259720) | 1306.075 | 1408.18 | 366.44 | 0.2306 |
| [e7286378](https://github.com/Layr-Labs/tpow.fast/actions/runs/51230797415) | 1306.493 | 1405.74 | 366.87 | 0.2779 |
| [21b5570c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51232093728) | 1302.500 | 1413.04 | 367.72 | 0.2818 |

In six pairs of successive runs
from 0xChqrles, the control was
the early release of PR 1195.
The other arm added the side
reads and exchange of PR 1340.
I compared all ten source files
within each arm. The medians
favored the combined changes in
five pairs, with a median gain
of 0.291 TOPS on the unrounded
rates. Only three of the six won
on the average of trials three
through five. This evidence is
weak for the sustained rate.

I combined the ring of PR 1329
and the dense two-dimensional
closing transfers of PR 1348.
Both have the same side reads
and split final upper transfer.
PR 1362 lost 3.858 TOPS to PR
1348. I omitted its second packer.

## Conversion

For a strip s, eleven warps
arrive at barrier five after all
their reductions. Warp zero joins
on the next visit before the Y3
credit. L3 acquires the credit
before the middle group reads
the slot in visit s plus three.
The exchange at step one returns
the four sums and clears their
aligned location. Each of the
6144 vectors in a strip has
one owner. The next use follows
publication. The last three
strips and supplemental units
stay in full precision.

I constrained the inputs to both
address calculations as in PR 1359.
At step three I read two bias
words and form the first pair,
then read the other two. Selector
0x3270 puts the high bytes in
positions three and one. Selector
0x5713 takes positions three,
one, seven and five across the
two results, in order. The other
pack sites keep their old code.

## Register limit

With nine early L3 pairs I found
an eight-byte frame and a spill
of one word each way. The store
at offset 0x2620 saved the even
phase in R14 to make room for the
zero operand of the exchange at
0x2710. The reload followed at
0x2720. Eight pairs still spilled.
The same was true after forcing
the rank or the pointer to be
recomputed, and when I tried
shortening the life of the parity
value at a subset of the waits.

Seven pairs fit with the original
phase expressions and the kernel
argument for the partial sums.
I kept six pairs on L4.

## Verification

I regenerated the handoff graph
and matched the PR 1251 model
with 846106880 nodes in the full
case. I also repeated the 45056
event test of the split weight,
including five injected faults.

I extracted the new conversion
and compared its addresses and
output against the full-load
version and a byte reference.
The host test models a unique
exchange by copying and clearing
16 bytes at an aligned location.
I checked the following totals
with address and undefined
behavior sanitizers.

| Coverage | Count |
|---|---:|
| Clear lines | 103626240 |
| Converted vectors | 215181312 |
| Fetches | 221989248 |
| Deferred reads | 105431040 |
| Bias visits | 50985664 |
| Bias words | 3263082496 |

The ring test caught 22 faults,
including changes to the selector
masks, the second offset, the
column and the packed destination.
The bias test caught all 18.
I also checked that the dense
weight, side, split and consumer
models are unchanged by this
conversion.

On CUDA 13.4.92, 61 of 64
bodies match PR 1329 byte for
byte. The three changes are
the closing workers.

| Worker | Old slots | New slots | Registers |
|---|---:|---:|---:|
| Square | 3840 | 3792 | 168 |
| Middle | 2136 | 2096 | 155 |
| Side | 5144 | 5160 | 160 |

No frames or spills remain. There
are 1190 plain matrix instructions
and 1936 of 1940 mixes have
opposite source parity. I checked
the exchange before the packed
store, eight reductions before
the last barrier five arrival,
and the projection release before
the W5 request. All six assembly
mutations failed the gate test.
CUDA 12.8.93 still matches all
63 bodies of PR 1329.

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
