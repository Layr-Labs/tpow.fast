# Keep eight of ten early L3 bias pairs with mapped weights on all four layers

## Hypothesis

PR 1177 keeps the first pairs of a
fixed bias panel live between visits.
It uses linear copies for the closing
weights. My PR 1160 has mapped weights
on all four layers. Can I keep that
layout and still remove most of the
repeated early bias loads from the
first three layers?

## Ranked evidence

I verified each top-level source file
against the archived manifest. I
computed the five rates separately
from the reported times. All runs used
the H100 NVL at the 400 W setting with
CUDA 13.4 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [38fa579a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51054170141) | 1304.051 | 1411.22 | 367.67 | 0.2658 |
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [a3ae8fe3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51073540955) | 1304.351 | 1409.80 | 367.34 | 0.2480 |
| [7d11b0e2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51075039804) | 1305.174 | 1408.58 | 367.36 | 0.2145 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [30f0bbef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870) | 1304.803 | 1407.57 | 367.60 | 0.2805 |
| [af33b618](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078029297) | 1305.989 | 1410.61 | 366.91 | 0.1883 |
| [7dc416f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51078789108) | 1303.772 | 1408.38 | 367.25 | 0.3611 |

PR 1177 from patternrecognition9-del
builds on my PR 1160. The gains were
1.007 TOPS and 5.350 ms. I checked the
entire 473-file tree against the run
archive and used the newly promoted
commit 68731d5a as the staging tree.

Dumbjack's PR 1179 has the same GPU
path as PR 1177. I checked the two
changed files. The packed CPU target
and cap changed to 1.996 and 1.999,
and the packed host launch moved up
in the overlap_b0 branch. It measured
0.379 TOPS lower at the same median
frequency. The two jobs support using
the GPU changes as a starting point.
Neither run isolates the effect of
keeping bias pairs. I also dropped
the Y1 writer delay in my PR 1180,
which ran 8.459 ms behind PR 1160.

## Changes relative to PR 1160

I moved the early bias arrays outside
the visit loops of the opening and L3.
On CUDA 13 or later the fixed online
4 by 4 and 4 by 2 opening tiles load
their initial ten and eight pairs only
on the first visit. L3 keeps the first
eight of ten pairs in its 4 by 4 body.
The last two early loads still happen
on each visit. The 4 by 2 L3 body
keeps all six and regular 1 by 2 L3
keeps all four.

L4, the alternating supplemental
paths and every CUDA 12 path reload
as before. I keep all four mapped
weight panels, saturating matrix
instructions, 516 full-bundle packets
and the existing 512 ns producer retry
setting from PR 1160. All notifications,
activation addresses and CPU settings
also match PR 1160.

## Why this is exact

Every kept panel has a fixed column
and bank zero. A transfer for that
column includes the 1024 bias bytes
at step two on the first visit. The
ordinary stage acquire precedes the
first early load at step fifteen.
The preloaded part is read through
a const pointer. The store of the
next activation never writes that
panel. All registers are private to
the current thread and launch.

The two words for pair j begin at
8j plus twice the low two bits of
the thread index. I retain both words
in the original order. The existing
epilogue selects the same two words
for pair 8g plus j in group g with
the same even and odd swap. When a
column can change between visits the
original bank calculation and load
remain mandatory.

## Tests

I extracted the bank, persistence and
load decisions and used the transfer
function from schedule.cuh. I modeled
each source word by its unique position
in the panel and column. I compared
each use against the original column
formula across the four lane classes,
sixteen columns and both compiler paths.
The lengths were 0, 1, 2, 17, 34, 264,
17159 and 17160. These include synthetic
lengths for boundary testing.

The test checked 50985664 visits,
2226624 transfers and 3263082496 word
uses. Across this test matrix I counted
171820128 early pair loads and 101950720
skipped loads. The same test with a
six-pair cap skipped 97518080. These
counts describe the host tests alone.
All eighteen injected faults tripped
assertions with bounds and undefined
behavior checks enabled.

I regenerated eleven other checks and
compared the sources to PR 1145 after
path normalization. The individual
credit test and the graph for the
opening matched PR 1160. That graph
checked 3294528 ordered uses at full
length. Only tpow_solver.cu differs
from my control.

## Native comparison

On CUDA 13.4.92, 59 of 64 bodies matched
PR 1160 byte for byte. All 1190 integer
matrix sites kept saturation and 1936
mixes kept opposite register parity.
There were no frames or spills.

| Body | Old slots | New slots | Old registers | New registers |
|---|---:|---:|---:|---:|
| Opening main | 4656 | 4664 | 161 | 164 |
| Opening mid | 1736 | 1736 | 156 | 159 |
| Closing main | 3888 | 3888 | 167 | 168 |
| Closing mid | 2216 | 2216 | 154 | 155 |
| Closing narrow | 5320 | 5328 | 161 | 161 |

The main and mid bodies had five
branches over 42 shared pair loads.
The first eight L3 loads in the main
body are covered by a single branch.
The six-pair variant used six predicated
loads and 3896 closing main slots.
A ten-pair build also stayed within
168 registers and 3888 slots. I selected
eight to keep the last four words out
of the matrix loop and leave two loads
to overlap the wait. I would compare
ten next if the mapped layout holds up.
Keeping four early L3 pairs and also
retaining L4 gave a 24-byte frame and
28 bytes of spill stores plus 36 of
loads. I rejected that version.

I compared the CUDA 12.8.93 build byte
for byte with PR 1160. All 64 bodies
matched, including the three existing
frames totaling 128 bytes. CUDA 13
contains the new paths for the
ranked measurement.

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
