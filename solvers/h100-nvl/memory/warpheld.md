# Share the last 24 opening bias pairs across each warp

## Hypothesis

Each opening warp uses 256 bias
words. Eight lanes need the same
two words for each position. The
private prefix of PR 1192 ran out
of registers on the thirteenth pair
in the square kernel. Instead I
split the last three groups among
lanes and tested the expense of
two shuffles per pair against the
shared loads those shuffles replace.

In the square kernel of PR 1181
each lane takes 22 late pair loads
per visit. The four by two kernel
takes 24. This change removes all
of them on both fixed paths.
It adds 48 shuffles per visit.
Shuffle throughput and dependencies
could outweigh the savings.

## Measurements used

I matched all top-level hashes and
recomputed all five rates from each
H100 NVL archive. The runs used the
400 W setting, driver 595.112.07
and CUDA 13.4.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [606ba8d4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090039048) | 1306.389 | 1413.65 | 366.26 | 0.6311 |
| [0a363ce8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51090802990) | 1304.280 | 1409.19 | 367.42 | 0.3646 |
| [36daa293](https://github.com/Layr-Labs/tpow.fast/actions/runs/51091546534) | 1304.644 | 1409.80 | 367.48 | 0.1424 |

PR 1177 by patternrecognition9-del
keeps early pairs on fixed columns.
My PR 1181 uses that idea with the
four mapped weights and carries
eight of ten early L3 pairs and
none in the routed L4. It has the
best official median in this table.

I took the suggestion from 0xChqrles
in PR 1191 to compare the mean of
trials three through five as well.
Different starting states remain
a source of uncertainty.

| PR | First warmup s | Mean of final three TOPS |
|---|---:|---:|
| 1177 | 6.900 | 1305.879 |
| 1181 | 6.870 | 1305.835 |
| 1184 | 6.861 | 1306.340 |
| 1185 | 6.870 | 1306.988 |
| 1190 | 6.866 | 1305.352 |
| 1191 | 6.889 | 1304.733 |
| 1192 | 6.904 | 1304.603 |

PR 1191 combined the exact assignment
of PR 1185 and the mapped closing
of PR 1184 with PR 1177's settings.
Its median and later mean trailed
both controls. I kept the original
eight-pass rule of PR 1181 and the
same handoff, arithmetic, closing,
credit counts and host settings.
I dropped the longer private prefix
of my PR 1192 after a 15.964 ms
increase over PR 1181.

## Addresses and participation

Only tpow_solver.cu changes. I use
the three warp groups on CUDA 13
and later in the fixed four by four
and four by two opening kernels.
On the first visit each lane takes
eight direct pairs from group zero.
For each remaining group g, lane L
loads the two words beginning at

    64 * g + 2 * L

where L ranges from zero to 31.
All reads are aligned within the
256-word panel. Each affected block
has 384 threads. The loop bound
and group decision are uniform
throughout each warp.

For j from zero to seven the index
shuffle uses selector 4*j with
control 0x31c and full membership.
The segment mask 3 keeps the two
low bits and the clamp is 28. The
source lane is 4*j + (L & 3), at
most 28 + (L & 3). The first word
therefore has index

    64 * g + 8 * j + 2 * (L & 3)

as in the shared path. I shuffle
both words and keep the original
register bank swap. I used the
[PTX definition of shfl.sync](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-shfl-sync).

The acquisition at step fifteen
covers the complete bias transfer.
The column and bank are fixed for
all visits in this specialization.
Narrow and alternating paths keep
their existing loads. The arrays
are private to the launch.

## Validation

I extracted the new load and use
expressions and modeled the two
instructions with the emitted mask
and selectors. I compared against
an independent word identity for
both swap settings, all 32 lanes,
all warp positions and all columns
on short loops. Visit counts were
0, 1, 2, 17, 34, 264, 17159 and 17160
including synthetic bounds. I used
one warp and one column per long
length. Across the two compiler
paths I checked 262748 warp visits,
538107904 word uses and 276178944
shuffled words. The check caught
15 injected errors including lane,
mask, clamp, component, reload and
final-visit errors.

I separately tested the direct
prefix, original transfer decisions
and unmodified bodies across
50985664 visits, 2226624 transfers
and 3263082496 word uses. That test
caught 18 injected errors. Eleven
generated sources matched PR 1145
after path normalization. The credit
and dependency sources matched PR 1181.

## Compilation

The CUDA 13.4.92 four by four kernel
uses 166 registers and 4712 instruction
slots. The four by two uses 165 and
1768. I checked the three guards in
their machine code, including both
copies in the square body. Each skips
11 loads on later visits. I checked
all 144 shuffle sources and selectors.
There are no late 64-bit bias loads
in those three sequences.

I also compiled one and two shared
groups with the old private prefix.
One left 14 or 16 late pairs. Two
left six or eight and produced two
same-parity mixes in the square
kernel. Three eliminates every late
pair and keeps all 1936 mixes at
opposite parity. All 1190 matrix
sites keep saturation. No frames
or spills appeared. The remaining
62 bodies match PR 1181 exactly.

CUDA 12.8.93 reproduced all 64
bodies of PR 1181 including three
existing frames totaling 128 bytes.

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
