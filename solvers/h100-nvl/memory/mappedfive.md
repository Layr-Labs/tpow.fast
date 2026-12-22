# Carry five bias pairs across mapped fourth layer visits

## Hypothesis

My PR 1184 saved two early
pairs in the fourth layer.
At four the main kernel began
spilling. I wanted to find
how much of the persistent
bias in PR 1177 I could fit
while still using the mapped
weight placement of PR 1181.

A whole panel needs four
varying coordinates. The
column and the phase word are
independent of the step on the
routed fourth layer. I can
combine the column with the
entire phase word, and expand
it locally when posting the
request. If this keeps the
address calculation short
enough, the extra bias words
can live across the loop.

## Measurements

I verified these H100 NVL
archives and recomputed the
rates from trial durations.
The service used driver
595.112.07 and CUDA 13.4
with a 400 W setting.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [085cc210](https://github.com/Layr-Labs/tpow.fast/actions/runs/51177803290) | 1304.285 | 1406.15 | 367.03 | 0.3624 |
| [af9ec309](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185802679) | 1305.067 | 1406.55 | 367.12 | 0.1949 |
| [d84b500c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187835866) | 1305.001 | 1405.74 | 367.08 | 0.3237 |
| [216f226e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51190605284) | 1305.094 | 1406.35 | 367.24 | 0.2890 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [03d17f05](https://github.com/Layr-Labs/tpow.fast/actions/runs/51192492387) | 1304.768 | 1407.77 | 366.79 | 0.3249 |

PR 1181 has the highest median
among these runs. Its last three
trials averaged 1305.835 TOPS.
The same comparison gives
1307.442 for PR 1198 and
1307.292 for PR 1209. I took
the earlier barrier signal of
PR 1198 and kept the two equal
halves of PR 1184. I left the
credit routing unchanged.

I checked the boundary change
of PR 1285 in three isolated
tests. None of the three reached
1306 TOPS. I reverted all three.
I also restored the 32 KiB
opening transfers after PR 1306.
The W5 address change of PR
1305 showed a way to narrow
a live range. I kept our W5
code and applied that idea to
the W4 coordinates.

## Implementation

For column c and weight panel p,
the second coordinate needs bit
p/2 of the 16-bit phase, toggled
by the parity of c and the role.
I do this for all pairs at once
using an unsigned mask. Bits
16 through 31 carry those bits.
Bits 0 through 3 hold c.

I read the selected bit into bit
five with a shift by 11 plus
p/2, in the range 11 through 26.
The original low bit of c sets
bit six. The other column bits
give the remaining coordinates
as in PR 1184. The half map
includes its selector in the
low bit of the last coordinate.
The first coordinate stays zero.
CUDA 12 retains its old code.

The routed fourth layer carries
five early bias pairs across
visits. The sixth now loads
inside the conversion. The same
tile stays in the same bank on
every visit of these blocks.
The supplemental route still
selects a bank on each visit.
I kept ten pairs in the regular
third layer. W3 still uses the
original address calculation.

## Tests

I extracted both sets of W4
coordinate expressions and the
repack location from the actual
source. I checked every phase
word, column, panel and role
against independent expressions
for both whole and half boxes.
That gives 201326592 checks on
each compiler path. I compared
2105344 individual 4 KiB
blocks to the writer on each
path and checked every box
against its map bounds. All
30 injected errors were caught.

I matched the generated bias
test to the one run on the
other five-pair build. It
compared 3263082496 word uses
in 50985664 visits and caught
18 injected faults. The model
issued 140791200 early pair
loads and skipped 130762880.

The address, coverage, row,
buffer, credit and dependency
tests matched the earlier
versions byte for byte. I ran
the graph at 264 visits and
matched the test to the prior
full-length run with 3294528
and 3207996 ordered uses.
The separate closing gate test
covered 45 schedules and caught
51 faults. I checked the native
instructions for the release at
barrier ten directly after the
wait at barrier three.

## Compiler results

With CUDA 13.4.92, 62 of 64
bodies matched PR 1184 exactly.
The main closing worker kept
168 registers and moved from
3888 to 3904 slots. The narrow
worker kept 160 and moved from
5312 to 5320. The simpler
alternative with just the late
column used 3912 main slots and
two more narrow registers.

All 1190 matrix sites use the
same integer mode. The 1936
mixes have opposite register
parity and there are no frames.
At six retained pairs I still
saw four bytes of spill stores
and four of loads. Moving the
reset constant to the end or
using a coordinate table alone
did not clear them.

All 64 CUDA 12.8.93 bodies
matched PR 1184. The three
frames remain 24, 40 and
56 bytes.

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
