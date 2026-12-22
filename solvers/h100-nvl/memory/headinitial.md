# Initialize twelve projection accumulators from three shared reads

## Hypothesis

Each L4 projection begins with
16 accumulator words per thread.
The starting values alternate.
The compiler can broadcast four
consecutive values from a single
shared address to all 32 lanes.
I want to save issue slots between
the last large step and the first
projection multiply. Nine fewer
instructions over twelve warps
and four schedulers would be 27
cycles if fully exposed, worth
about 0.32 ms over 16645 visits
at 1410 MHz. Latency and power
can change the result.

## Measurements used

I compared the top-level sources
and verified the five trial rates
on the H100 NVL at the 400 W setting
with CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [9bf79d9e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51103599277) | 1306.622 | 1411.62 | 366.75 | 0.6050 |
| [403a09fa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51105117131) | 1306.262 | 1413.04 | 366.55 | 0.6270 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [fb31a02f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51128648491) | 1305.409 | 1407.16 | 367.16 | 0.2631 |

PR 1202 used volatile shared reads
on the first three hidden layers.
PR 1203 used eight of them during
the L4 projection to reset the
next tile. I retained the original
resets in PR 1198. Its last three
trials averaged 1307.442 against
1305.283 in PR 1203.

My PR 1224 shortened the largest
early packet but averaged 1305.845
in its last three trials. I kept
the original transfer schedule
for this independent test.

## Shared storage

Only tpow_solver.cu differs from
PR 1198. Each closing block serves
one of L3 or L4 for its entire life.
The role is uniform across the
block. The existing final 16 bytes
of shared storage have a use in
the L3 path. The current L4 path
uses scalar resets for the next
tile and never reads this vector.

At block entry, thread zero keeps
the ordinary four 0x2a8000 values
in L3 and all unrouted paths.
Only a routed L4 block on CUDA 13
selects a projection vector.

| Byte offset in vector | Value |
|---:|---:|
| 0 | 0x42c000 |
| 4 | 0x02c000 |
| 8 | 0x42c000 |
| 12 | 0x02c000 |

The vector follows both eight-byte
head barriers. Its start is aligned
to 16 bytes. The store precedes the
proxy fence and cluster rendezvous.
Nothing writes the vector later.
The fallback head calls retain
their ordinary initialization.

I load this vector into each of
the first three groups of four
projection accumulators. The
last four get their original
scalar initializers. The first
matrix instruction retains its
incoming accumulator. No bias,
W5, pairing, packing or reduction
is changed.

Each partial has magnitude at
most 4194304. The even partial
with its initial value is between
180224 and 8568832. Even sixteen
maxima sum to only 137101312.
There can be no carry into the
next word. The odd column keeps
its original modular addition.
The bias correction still removes
sixteen initial values in both
columns.

## Alternatives and native code

I tested ordinary and volatile
reads. On CUDA 13.4.92 four
volatile reads gave an eight
byte frame with four bytes each
of spill stores and loads. Moving
the reads past the conversion
had the same cost. I excluded
both versions.

Four ordinary requests coalesced
into one native vector read and
twelve register copies. Two and
three volatile requests survived
as written. Each of these three
builds has 168 registers and
3784 slots in the square closing
body compared with 3776 in the
parent. They have no frames or
spills. I chose three broadcasts
to minimize the initialization
instruction count among them.

| Initialization | LDS.128 | Scalar | First projection | Return join |
|---|---:|---:|---:|---:|
| PR 1198 | 0 | 16 | 3302 | 3323 |
| Ordinary | 1 | 12 | 3309 | 3330 |
| Two | 2 | 8 | 3306 | 3327 |
| Three | 3 | 4 | 3308 | 3329 |

The positions are zero-based
instruction slots. The three
reads at 3210, 3213 and 3217
use address 0x38850 and start
at R24, R28 and R32. The W5
acquire at 3218 and the remaining
conversion separate them from
the first multiply. I checked
the original gate order, eight
matrix instructions, wait, return
and eight paired adds. The other
62 bodies match. All 1190 plain
matrix instructions and 1936
mixes at opposite parity remain.

## Host checks

I extracted the new initialization
and role selection and translated
the reads after checking their
operands and address. The test
feeds the actual start values to
the paired reduction model. I
tested the two roles, both
compiler branches and both
routing choices, including the
regular L3 reset values.

For each of the five variants
I checked 1536 L3 setups and
1025536 projection initializations,
including all 384 thread indices.
I shuffled the sixteen additions
per output for 2000 test units.
I checked the resulting 8192000
paired additions, 3072000 bytes
over three readers and 128 tail
sizes. The tests included extremal
and random partials. Each detected
all 30 injected faults, including
an L3 vector overwrite, a displaced
load and an incorrect odd value.

The generated coverage, walk, host,
dirty buffer, row graph, bias, D4,
addresses and credit tests matched
the controls after path normalization.
On CUDA 12.8.93, all 63 bodies
match PR 1198, including the
original 24 and 56 byte frames.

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
