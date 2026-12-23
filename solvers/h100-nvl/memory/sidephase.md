# Combine cyclic side reads with three senders on the early W4 panel

## Aim

I combined my three-sender
projection boundary from PR 1209
with the cyclic copies from
0xChqrles in PR 1322. The former
changes the upper half of the
last request by the square L4
blocks. The latter changes how
four pairs of side blocks fetch
the same two weight columns in
L2 and L3. Can the copy order
save energy while keeping the
shorter requests at the boundary?

I kept my PR 1198 signal from
group two before the W5 load.
This is earlier than the one in
PR 1322. Only the two side kernels
change relative to PR 1209.

## Evidence

I recomputed all five official
rates per entry on the 400 W
H100 NVL with driver 595.112.07
and CUDA 13.4.92.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [57d09149](https://github.com/Layr-Labs/tpow.fast/actions/runs/51111800425) | 1307.587 | 1411.62 | 366.24 | 0.4317 |
| [93811775](https://github.com/Layr-Labs/tpow.fast/actions/runs/51112558967) | 1306.463 | 1409.19 | 366.21 | 0.3019 |
| [c16725d6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51118415168) | 1306.319 | 1410.00 | 367.16 | 0.3294 |
| [97d416ef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51182284278) | 1303.117 | 1399.26 | 368.06 | 0.5279 |
| [e5db5074](https://github.com/Layr-Labs/tpow.fast/actions/runs/51187148790) | 1306.107 | 1407.57 | 367.35 | 0.2127 |
| [9cff07c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51193127027) | 1305.741 | 1407.77 | 367.45 | 0.2294 |
| [0b54c007](https://github.com/Layr-Labs/tpow.fast/actions/runs/51203775052) | 1307.833 | 1409.59 | 366.24 | 0.4889 |
| [895c06a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51204388654) | 1306.056 | 1409.19 | 367.28 | 0.3379 |
| [5892f6c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51205889891) | 1302.822 | 1408.18 | 367.63 | 1.0502 |

PRs 1195, 1210, 1215, 1291, 1298
and 1307 used identical top level
sources. The run medians ranged
from 1303.117 to 1306.560. The
newer PR 1322 averaged 1305.989
over its final three timed trials.
I cannot call that a gain relative
to PR 1195. Its author reports
a 0.92 TOPS advantage with a
standard error of 0.29 in seven
paired rounds on another NVL.
The private runs are a reason
to test a new combination here.

In contrast my PR 1323 averaged
1299.596 over the last three
trials using widely spaced runs.
I removed that page placement.
PR 1209 averaged 1307.292 on
the same measure. It is the
direct control for this test.

## Destination and completion

Each side block must store
two 32768 byte panels. They
are 524288 bytes apart at the
source and 57344 apart at the
destination. Side blocks in
the same column can reach a
step at slightly different
times. I use a common rate of
112 bytes per clock, following
the measurement in PR 1322.

For any clock value, one bit
chooses the first panel. I choose
an odd multiple of 128 bytes
from 128 through 32640 as the
cut. I copy the suffix into place,
then the entire other panel and
then the prefix. All three commands
have positive aligned lengths.
They signal the same existing
barrier. Their total is always
65536 bytes. Even clock wrap,
a different clock per block or
a different order of completion
cannot change the result.

The regular L2 side pairs read
the plain W2 buffer. The opening
square, middle and supplemental
paths are unchanged. The regular
L3 side pairs already have plain
W3. The other L3 and all L4
blocks retain their prior paths.
The claim under test is that
some overlapping reads of the
same lines can be combined in
hardware. Nothing waits to make
that happen.

## Checks

I extracted the position and
address calculations and replaced
only the clock read and copy
instructions with host recorders.
For every low 16-bit phase with
alternating high bits I checked
the two layers, two physical
stages, sixteen panel pairs and
two columns. The host checked
25165824 requests covering
549755813888 bytes. It verified
alignment, source identity,
disjoint destination intervals,
barrier address and byte count.
All ten deliberate errors were
caught. Address and undefined
behavior sanitizers were enabled.

I reproduced the PR 1209 high
panel test and checked all
1065280 receiver visits on
both compiler paths. The early
weights still divide into 12,
12 and 8 KiB portions. The
return graph orders 45056 events
and detects all five faults.
I matched the coverage, dirty
buffer, address, bias, schedule
and credit tests to the parent
and reran the gate model over 45
schedules with 51 faults. I
checked the projection signal
order in disassembly, including
six deliberate errors.

## Generated code

CUDA 13.4.92 has no frames
or spills. The opening side
kernel grows from 8080 to 8104
instruction slots and holds
162 registers. The closing
side grows from 4896 to 5144
and holds 160. All other 61
bodies match PR 1209 byte for
byte. I counted 1190 plain
matrix instructions and all
1936 mixes have opposite source
parity. On CUDA 12.8.93 all 63
bodies are unchanged including
the two existing frames.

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
